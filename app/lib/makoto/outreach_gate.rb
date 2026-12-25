module Makoto
  # 自分から話しかけるかの門（#780・設計は #739）。⚠ **黙って可否だけ返す** — `ChatGate#decide` と違い、決まった文を
  # 返さない（話しかけていない相手へ「フォローしてから」「上限です」を送らない）。
  #
  # - 🔴 **既定は閉じている**（`/chat/outreach/enabled: false`）。⚠ `/chat/enabled: false`（困ったときの止め方）でも閉じる
  # - 🔴 **費用の歯止めは試行（LLM を呼んだ回数）で持つ。**「迷ったら話しかけない」が効くほど、投稿にならない
  #   呼び出しが増えるため。投稿の上限は別に見る
  # - ⚠ **抽選はしない**（候補が 1 日 1〜2 件しか無く、外すとほとんど当たらない・#739）。候補が複数なら、
  #   人を一様に選び、その人の最新の 1 件にする（多く書く人に偏らせない）
  # - ⚠ 窓はどれも「今から遡る」幅（`ChatGate` と同じ・日付の変わり目では戻らない）
  # - 記録は `chat_event` の kind（`outreach_try` ＝ LLM を呼んだ・`outreach` ＝ 投稿した）。⚠ 返事の上限
  #   （kind `respond`）には数えない
  #
  # ⚠ 手本は pooza/hadlar の `TeaseGate`（pooza/hadlar#36）。
  class OutreachGate
    include Package

    TRY = :outreach_try
    POST = :outreach
    DAY = 86_400

    # @param repository [ChatRepository, nil] ⚠ テストが差し替える
    # @param random [Random, nil] ⚠ テストが差し替える
    def initialize(repository: nil, random: nil)
      @repository = repository
      @random = random || Random.new
    end

    def self.enabled?
      config = Config.instance
      return config['/chat/enabled'] == true && config['/chat/outreach/enabled'] == true
    end

    # 閉じている理由。⚠ **開いていれば nil。**
    # @return [Symbol, nil]
    def closed_reason(now = Time.now)
      return :disabled unless self.class.enabled?
      return :try_limit if repository.count(TRY, now - DAY) >= limit('try_per_day')
      return :post_limit if repository.count(POST, now - DAY) >= limit('post_per_day')
      return nil
    end

    # 候補（`OutreachCandidates` を通ったもの）から 1 件を選ぶ。⚠ **選べるものが無ければ nil。**
    # 🔴 **一度試した投稿は選ばない**（再起動しても・相手ごとの間隔を短く設定しても）。
    # @param statuses [Array<Hash>]
    # @return [Hash, nil]
    def pick(statuses, now = Time.now)
      fresh = statuses.reject {|status| repository.recorded_status?(TRY, status['id'])}
      by_account = fresh.group_by {|status| status.dig('account', 'id').to_s}
      by_account.reject! {|id, _| resting?(id, now)}
      return nil if by_account.empty?
      id = by_account.keys.sort[@random.rand(by_account.size)]
      return by_account[id].max_by {|status| status['id'].to_i}
    end

    # ⚠ **LLM を呼ぶ前に書く**（呼んだ後に落ちても、同じ投稿をもう一度試さない）。
    def record_try(status, now = Time.now)
      return record(status, TRY, now, status_id: status['id'])
    end

    def record_post(status, now = Time.now)
      return record(status, POST, now)
    end

    private

    # その相手には、まだ間を置くか。
    def resting?(id, now)
      return true if recorded?(TRY, id, now - duration('try_interval'))
      return recorded?(POST, id, now - duration('post_interval'))
    end

    def recorded?(kind, id, since)
      return repository.count(kind, since, account_id: id).positive?
    end

    def record(status, kind, now, status_id: nil)
      account = status['account']
      return repository.record(account['id'], account['acct'], kind, now, status_id:)
    end

    def limit(key)
      count = config["/chat/outreach/limit/#{key}"]
      return count if count.is_a?(Integer) && count.positive?
      raise Ginseng::ConfigError, "outreach: bad limit #{key} '#{count}'"
    end

    def duration(key)
      value = config["/chat/outreach/limit/account/#{key}"]
      seconds = Fugit::Duration.parse(value.to_s)&.to_sec
      return seconds if seconds&.positive?
      raise Ginseng::ConfigError, "outreach: bad #{key} '#{value}'"
    end

    def repository
      @repository ||= ChatRepository.new
      return @repository
    end
  end
end
