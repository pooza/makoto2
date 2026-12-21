module Makoto
  # チャットボットに渡す「いま」と「最近の自分の投稿」（#624 / #652）。→ `ChatModel#memory_blocks`
  #
  # ## 🔴 キャッシュの印より後ろに置く
  #
  # 指示書＋台帳は誰へも同じなのでキャッシュしている（大きさは `makoto chat try` の `cache write` で数える）。ここは毎回変わる（時刻）・日に何度も
  # 変わる（投稿）ので、⚠⚠ **その前に置くとキャッシュが毎回外れる。**最後の塊として、印を付けずに足す。
  # ⚠ そのぶんは毎回ふつうの単価で読まれる（数百トークン・1 応答 約 $0.001〜0.003 増える）。
  #
  # ## 渡すもの
  #
  # - いまの日時（曜日つき）。⚠ 実況の振りに「いつの何の実況か」を分からせるため（#652）
  # - 自分の投稿のうち、`/chat/memory/hours` 以内のもの（返信・ブーストは除く・新しい順・`/chat/memory/max_posts` まで）。
  #   ⚠ 朝挨拶の本文は DB に残っていない（曲紹介の履歴は曲の鍵だけ）ので、**Mastodon に出たものを正本として引く**
  #
  # ## 🔴 引けなくても止めない
  #
  # 投稿が引けなければ「いま」だけを渡す（ログに残す）。⚠ 引けたものは `/chat/memory/refresh` のあいだ覚える
  # （メンションのたびに Mastodon を引かない）。
  #
  # 最近のニュースの見出し（#653 → `ChatNews`）も、この塊の後ろに足す（`/chat/news/enabled`・引けたときだけ）。
  #
  # 🔴 **短く待ち、引けなければ `/chat/lookup/backoff` のあいだ引きに行かない**（#680 の B1 → `ChatLookup`）。
  # 🔴 **引けない状態が続いたら気づけるようにする**（#680 の B4）— 引けなくなった 1 回目だけ Sentry へ送り、
  # 続いていることは `makoto status` の warning が言う（→ `Health#chat_trace_warnings`）。⚠ 1 回引ければ消える。
  class ChatMemory
    include Package
    include ChatLookup

    WEEKDAYS = ['日', '月', '火', '水', '木', '金', '土'].freeze
    # ⚠ 1 本の上限（字）。曲紹介はリンクを除けば 150 字ほど。
    POST_MAX_LENGTH = 200
    DEADLINE_MESSAGE = 'memory: deadline'.freeze
    # 渡す公開範囲（フォロワー限定・DM は渡さない — 会話の相手が見られない投稿を話さない）。
    VISIBILITIES = ['public', 'unlisted'].freeze

    # @param service [MastodonService, nil] ⚠ テストが差し替える
    # @param news [ChatNews, nil] ⚠ テストが差し替える
    # @param record [Boolean] 痕跡に書くか。⚠⚠ **常駐だけが書く**（`chat try` の CLI は書かない・#640 / #701）
    def initialize(service: nil, news: nil, record: true)
      @service = service
      @news = news
      @record = record
      @posts = nil
      @fetched_at = nil
      @failed_at = nil
    end

    # @param now [Time]
    # @return [String]
    def to_prompt(now = Time.now)
      lines = ['## いま', '', "#{self.class.format_time(now, date: true)}（日本時間）"]
      posts = recent_posts(now)
      if posts.any?
        lines.push('', '## 最近の自分の投稿（新しい順）', '',
          'あなた（真琴）が自分で投稿したもの。自分のしたこととして話してよい。', '')
        posts.each {|post| lines.push("- #{post[:at]}　#{post[:text]}")}
      end
      headlines = news_prompt(now)
      lines.push('', headlines) if headlines
      return lines.join("\n")
    end

    # @return [Array<Hash>] `{at:, text:}`
    def recent_posts(now = Time.now)
      since = now - (setting('hours').to_f * 60 * 60)
      posts = statuses(now).filter_map do |status|
        at = Time.parse(status['created_at'].to_s)
        next unless at >= since
        next unless VISIBILITIES.include?(status['visibility'])
        text = self.class.text_of(status)
        next if text.empty?
        {at: self.class.format_time(at, date: true), text: text}
      rescue ArgumentError
        next
      end
      return posts.first(setting('max_posts').to_i)
    end

    # 🔴 **ホストの TZ ではなく `/scheduler/timezone` で出す**（PR #665 の Codex の P2）— UTC のホストでは
    # 日曜 08:40 が土曜 23:40 になり、実況の曜日を取り違える（→ `MessageSelector#date_of` と同じ正本）。
    def self.format_time(time, date: false)
      zone = TZInfo::Timezone.get(Config.instance['/scheduler/timezone'])
      time = zone.utc_to_local(time.getutc)
      clock = time.strftime('%H:%M')
      return clock unless date
      return "#{time.strftime('%Y-%m-%d')}（#{WEEKDAYS[time.wday]}）#{clock}"
    end

    # ⚠ リンクは落とす（長いうえ、話の中身にならない）。
    def self.text_of(status)
      text = ChatThread.text_of(status).gsub(%r{https?://\S+}, '').gsub(/[ \t]+\n/, "\n")
      text = text.gsub(/\n{2,}/, "\n").strip.tr("\n", ' ')
      return text.length > POST_MAX_LENGTH ? "#{text[0, POST_MAX_LENGTH]}…" : text
    end

    private

    def statuses(now)
      return @posts if @posts && @fetched_at && (now - @fetched_at) < refresh_seconds
      return @posts || [] if backing_off?(@failed_at, now)
      @posts = fetch_statuses
      @fetched_at = now
      @failed_at = nil
      available
      return @posts
    rescue => e
      # 🔴 **何で落ちても返事は止めない**（1.1 のリリース前レビュー）— 400 / 404 は `GatewayError` ではなく、
      # 受けを絞ると返事ごと落ちていた。前に引けたものがあればそれを使う。
      logger.warn(chat: 'memory', message: 'own statuses unavailable', error_class: e.class.name,
        reason: reason(e))
      unavailable(e, now)
      return @posts || []
    end

    # 🔴 **実際の時間で締め切る**（#803）。`http.timeout` は 1 回の待ちごとで、応答しない相手への GET は `Net::HTTP` が
    # 自分で 1 回やり直すので、上限の 2 倍（10.1 秒・2026-12-21 実測）待っていた。
    # ⚠ 例外のクラスは渡さず、外で包む（→ `ChatArticle#fetch`）。
    def fetch_statuses
      limit = [setting('max_posts').to_i * 2, 40].min
      return Timeout.timeout(lookup_timeout) {service.own_statuses(limit:)}
    rescue Timeout::Error
      raise Ginseng::GatewayError, DEADLINE_MESSAGE
    end

    # ログに残す理由。⚠ こちらで文を決めた締め切りだけ（ほかの例外の文には何が入るか分からない）。締め切りで切ると
    # ginseng の側のエラー行が出ないので、ここに残さないと無応答だったことが分からない（v1.5.3 のリリース前レビュー）。
    def reason(error)
      return error.message == DEADLINE_MESSAGE ? error.message : nil
    end

    # ⚠ 痕跡を書けなくても返事は止めない。🔴 **引けた回の後始末で落ちても「引けない」にしない**（引けた投稿は使う・#701 の緑）
    # — 消すのが引く処理の rescue の内側にあったので、痕跡が書けない（ディスクが一杯など）と warning とログに出ていた。
    def available
      Heartbeat.clear_chat_memory_unavailable if @record
    rescue => e
      logger.error(chat: 'memory', error: e)
    end

    # ⚠ 痕跡を書けなくても返事は止めない。
    def unavailable(error, now)
      @failed_at = now
      return report_error(error, chat: 'memory') unless @record
      first = Heartbeat.chat_memory_unavailable_since.nil?
      Heartbeat.record_chat_memory_unavailable(now:)
      report_error(error, chat: 'memory') if first
    rescue => e
      logger.error(chat: 'memory', error: e)
    end

    def news_prompt(now)
      return nil unless config['/chat/news/enabled'] == true
      return (@news ||= ChatNews.new).to_prompt(now)
    end

    def refresh_seconds
      seconds = Fugit::Duration.parse(setting('refresh').to_s)&.to_sec
      return seconds if seconds&.positive?
      raise Ginseng::ConfigError, "chat: bad memory refresh '#{setting('refresh')}'"
    end

    def setting(key)
      return config["/chat/memory/#{key}"]
    end

    def service
      return @service ||= MastodonService.new.tap {|service| quick(service.http)}
    end
  end
end
