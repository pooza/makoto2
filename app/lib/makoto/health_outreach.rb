module Makoto
  # 自分から話しかける側の見回りが落ち続けていること（v1.6.0 のリリース前レビュー）。`Health` に混ぜる。
  module HealthOutreach
    # 続けて何回落ちたら言うか（既定は 10 分おきなので 30 分ほど）。
    OUTREACH_FAILURE_LIMIT = 3

    private

    # ⚠ 閉じているなら言わない（前に開けていたときの痕跡が残っていても）。
    def outreach_warnings
      return [] unless OutreachWorker.enabled?
      failures = Heartbeat.outreach_failures
      return [] if failures < OUTREACH_FAILURE_LIMIT
      since = Heartbeat.outreach_failed_since&.getlocal&.iso8601
      return ["outreach patrol failed #{failures} times in a row (since #{since})"]
    end
  end
end
