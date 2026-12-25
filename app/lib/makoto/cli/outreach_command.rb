module Makoto
  # 自分から話しかける形（#739）の運用操作。
  class OutreachCommand < Thor
    include Package

    def self.exit_on_failure?
      return true
    end

    # 🔴 **投稿しない・LLM を呼ばない**（課金なし・#779）。ホームを引いて、絞り込みの結果だけを見せる。
    # ⚠ **本文は出さない**（メンバーの書いたもの。URL と理由だけ）。
    desc 'preview', 'ホームを引いて、話しかける候補の絞り込みの結果を表示する（投稿しない・課金なし）'
    option :all, type: :boolean, default: false, desc: '落とした投稿も理由つきで表示する'
    def preview
      results = mastodon.home_timeline.map {|status| [status, candidates.reason(status)]}
      results.each {|status, reason| print_result(status, reason) if reason.nil? || options[:all]}
      print_summary(results.map(&:last))
    rescue Ginseng::Error => e
      warn "候補を調べられませんでした: #{error_message(e)}"
      exit 1
    end

    private

    def print_result(status, reason)
      puts "#{reason || 'ok'} @#{status.dig('account', 'acct')} #{status['url'] || status['uri']}"
    end

    def print_summary(reasons)
      puts "#{reasons.count(&:nil?)} / #{reasons.size} passed"
      counts = reasons.compact.tally
      puts counts.map {|reason, count| "#{reason}: #{count}"}.join(' ') if counts.any?
    end

    # ⚠ テストが差し替える（`@candidates`）。
    # ⚠ **一覧は CLI 用に別に持ち、痕跡に書かない**（#640）。
    def candidates
      @candidates ||= OutreachCandidates.new(
        own_id: mastodon.account['id'],
        followed_by: ->(id) {roster.include?(id)},
      )
      return @candidates
    end

    def roster
      @roster ||= FollowerRoster.new(record: false)
      return @roster
    end

    # ⚠ テストが差し替える（`@mastodon`）。
    def mastodon
      @mastodon ||= MastodonService.new
      return @mastodon
    end
  end
end
