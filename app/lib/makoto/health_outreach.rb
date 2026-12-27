module Makoto
  # 自分から話しかける側の見回りが落ち続けていること（v1.6.0 のリリース前レビュー）。`Health` に混ぜる。
  module HealthOutreach
    # 続けて何回落ちたら言うか（既定は 10 分おきなので 30 分ほど）。
    OUTREACH_FAILURE_LIMIT = 3

    private

    # ⚠ 閉じているなら言わない（前に開けていたときの痕跡が残っていても）。
    def outreach_warnings
      return [] unless OutreachWorker.enabled?
      results = []
      failures = Heartbeat.outreach_failures
      if failures >= OUTREACH_FAILURE_LIMIT
        since = Heartbeat.outreach_failed_since&.getlocal&.iso8601
        results.push("outreach patrol failed #{failures} times in a row (since #{since})")
      end
      # 🔴 **一覧が古すぎて話しかけるのをやめている**（#839）。⚠ 見回りは落ちないので、回数には出ない。
      outdated = Heartbeat.followers_outdated_since&.getlocal&.iso8601
      results.push("outreach is stopped: followers are outdated since #{outdated}") if outdated
      return results
    end
  end
end
