module Makoto
  # 自分から話しかける常駐のスレッド（#783・設計は #739）。門 → ホーム → 絞り込み → 選ぶ → LLM → 投稿（または下書き）。
  #
  # - 🔴 **起こすのは開いているときだけ**（`OutreachGate`）。⚠ 既定は閉じている。🔴 **返事ができない常駐（キーが無い・受信を
  #   切っている）では起こさない** — 話しかけた相手の「話しかけないで」を受け取れない（#782）。⚠ 日付を騙している間も
  #   起こさない（投稿の古さを測れない）
  # - 🔴 **下書きモード**（`/chat/outreach/draft`・既定 true）: 投稿する代わりに、相手の投稿の URL と一言をオーナーへ DM する。
  #   ⚠ 下書きも上限・間隔に数える（本番と同じ頻度で見るため）
  # - 🔴 **LLM を待った後に、もう一度絞り込みを通す** — 待つ間に、実況の窓に入る・古くなる・「話しかけないで」と
  #   言われることがある
  # - 🔴 **回数は、LLM を呼ぶ前・投稿する前に数える。**途中で落ちたら、話しかけない側に倒れる（続けて話しかけない）
  # - 🔴 **返すのは `unlisted`**（タイムラインを埋めない）。本文の `@` はメンションにしない（→ `ChatThread.unmention`）
  # - 🔴 **スレッドを死なせない**（#611）。落ちてもログと Sentry に残して、次の回へ
  # - ⚠⚠ **相手の本文も一言もログに出さない**（長さだけ）。⚠ 下書きの DM は一言を含む（オーナーにだけ届く）
  #
  # ⚠ 手本は pooza/hadlar の `TeaseWorker`（pooza/hadlar#38）。
  class OutreachWorker
    include Package

    FALLBACK_INTERVAL = 600

    attr_reader :thread

    # 届いたメンションを処理し終えているか（`-> Boolean`・#839 → `MakotoDaemon#outreach_worker`）。
    # 🔴 **渡さなければ話しかけない。**
    attr_writer :ready

    # @param service [MastodonService, nil] ⚠ テストが差し替える
    # @param gate [OutreachGate, nil] ⚠ テストが差し替える
    # @param candidates [OutreachCandidates, nil] ⚠ テストが差し替える
    # @param model [ChatModel, nil] ⚠ テストが差し替える
    # @param sleeper [#call, nil] ⚠ テストが差し替える
    def initialize(service: nil, gate: nil, candidates: nil, model: nil, sleeper: nil)
      @service = service
      @gate = gate
      @candidates = candidates
      @model = model
      @ready = -> {false}
      @sleeper = sleeper || ->(seconds) {sleep(seconds)}
      @stopping = false
    end

    def self.enabled?
      return OutreachGate.enabled? && ChatResponder.enabled? && !TimeTravel.active?
    end

    # `makoto status` に出す状態（→ `Heartbeat.touch`）。⚠ **`false` と書いたときだけ下書きを外す。**
    # @return [Symbol] :off / :draft / :on
    def self.mode
      return :off unless enabled?
      # ⚠ 空なら下書き（`[]` は例外を上げる・#839）。
      return :draft if Config.instance.blank_value?('/chat/outreach/draft')
      return Config.instance['/chat/outreach/draft'] == false ? :on : :draft
    end

    # `makoto status` の `outreach` の行。🔴 **開けたつもりなのに閉じているときは、理由も言う**（#839）。
    # @return [String]
    def self.state
      reason = off_reason if mode == :off
      return reason ? "off (#{reason})" : mode.to_s
    end

    # ⚠ **`/chat/outreach/enabled` を開けていなければ nil**（閉じているのが既定）。
    def self.off_reason
      config = Config.instance
      return nil unless config.on?('/chat/outreach/enabled')
      return 'chat is disabled' unless config.on?('/chat/enabled')
      return 'streaming is disabled' unless MentionListener.enabled?
      return 'no API key' unless ChatModel.enabled?
      return 'time travel' if TimeTravel.active?
      return nil
    end

    def start
      return nil unless self.class.enabled?
      @thread ||= Thread.new do
        Thread.current.name = 'makoto-outreach'
        run
      end
      return @thread
    end

    # ⚠ **TERM の trap から呼ばれる**ので Mutex を掴まない（→ `MentionListener#stop`）。
    def stop
      @stopping = true
      return nil unless @thread
      @thread.kill
      @thread.join(MentionListener::JOIN_TIMEOUT)
      return nil
    rescue ThreadError
      return nil
    end

    # 🔴 **起き上がって 1 回目は、間隔を置いてから**（#839）。⚠⚠ 直後は、止まっていた間のメンションに追いつく
    # （→ `MentionCatchUp`）ので、その中の「話しかけないで」を処理する前に、同じ人へ話しかけうる。⚠ 間隔を過ぎても
    # 追いついていなければ、`patrol` が見送る（`not_ready`）。
    def run
      until @stopping
        @sleeper.call(interval)
        patrol unless @stopping
      end
    end

    # 1 回ホームを見る。⚠ **例外を上げない。**
    # @return [Symbol] 結果（ログと同じ）
    def patrol
      closed = gate.closed_reason
      # 🔴 **届いたメンションを処理し終えるまで話しかけない**（#839）。⚠⚠ その中に「話しかけないで」がありうる。
      closed ||= :not_ready unless @ready.call
      return done(:closed, reason: closed) if closed
      reasons = service.home_timeline.to_h {|status| [status, candidates.reason(status)]}
      passed = reasons.select {|_, reason| reason.nil?}.keys
      status = gate.pick(passed)
      # ⚠ 何で落ちたかの件数を残す（本番のホームで、どれだけ候補が出るかを後から見る・#784）。
      result = reach_out(status) if status
      result ||= done(:none, passed: passed.size, dropped: reasons.values.compact.tally)
      # 🔴 **最後まで回れてから消す**（PR #840 の Codex の P2）。⚠ ホームを読めた時点で消すと、その後で落ち続けても 1 回のままになる。
      Heartbeat.clear_outreach_failures
      return result
    rescue => e
      logger.error(outreach: 'patrol', error: e)
      failed(e)
      return :error
    end

    private

    # 🔴 **落ち始めの 1 回だけ Sentry へ**（10 分ごとに送り続けない）。続いていることは `makoto status` の warning が言う
    # （→ `Health#outreach_warnings`）。⚠ 痕跡を書けなければ送る。
    def failed(error)
      report_error(error, outreach: 'patrol') if Heartbeat.record_outreach_failure == 1
    rescue => e
      logger.error(outreach: 'patrol', error: e)
      report_error(error, outreach: 'patrol')
    end

    def reach_out(status)
      gate.record_try(status)
      reply = model.reach_out(ChatThread.text_of(status))
      return done(:failed, status_id: status['id']) unless reply
      return done(:silent, status_id: status['id']) if reply.silent?
      reason = candidates.reason(status)
      reason ||= :not_ready unless @ready.call
      return done(:dropped, status_id: status['id'], reason: reason) if reason
      gate.record_post(status)
      result = draft? ? draft(status, reply.text) : post(status, reply.text)
      return done(result, status_id: status['id'], length: reply.text.length)
    end

    def post(status, text)
      service.post_status(
        "@#{status.dig('account', 'acct')} #{ChatThread.unmention(text)}",
        visibility: 'unlisted',
        in_reply_to_id: status['id'],
        idempotency_key: "makoto-outreach-#{status['id']}",
      )
      return :posted
    end

    # 🔴🔴 **相手をメンションしない**（→ `ChatOwnerNotice#notify_owner`）。⚠ DM は本文でメンションした全員に届く。
    def draft(status, text)
      acct = status.dig('account', 'acct').to_s.delete_prefix('@')
      body = [
        "@#{config['/chat/owner']} 〔下書き〕#{acct} さんへ（まだ投稿していません）",
        ChatThread.safe_url(status),
        ChatThread.unmention(text),
      ].join("\n")
      key = "makoto-outreach-draft-#{status['id']}"
      service.post_status(body, visibility: 'direct', idempotency_key: key)
      return :drafted
    end

    def draft?
      return self.class.mode != :on
    end

    def done(result, **fields)
      logger.info(outreach: 'patrol', result: result, **fields)
      return result
    end

    def interval
      # ⚠ 空でも例外にしない（ここで落ちるとスレッドが死ぬ・#839）。
      key = '/chat/outreach/interval'
      value = config[key] unless config.blank_value?(key)
      seconds = Fugit::Duration.parse(value.to_s)&.to_sec
      return seconds if seconds&.positive?
      logger.error(outreach: 'patrol', message: 'bad interval', value: value.to_s)
      return FALLBACK_INTERVAL
    end

    def service
      return @service ||= MastodonService.new
    end

    def gate
      return @gate ||= OutreachGate.new
    end

    def candidates
      return @candidates ||= OutreachCandidates.new(own_id: service.own_id)
    end

    def model
      return @model ||= ChatModel.new
    end
  end
end
