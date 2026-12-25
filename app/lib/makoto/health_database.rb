module Makoto
  # DB の版がコードより古いまま起き上がったこと（#839 → `DatabaseCheck`）。`Health` に混ぜる。
  module HealthDatabase
    private

    # ⚠ **常駐が起き上がったときに見た版で言う**（後からマイグレーションを当てても、再起動するまで返事の側は止まったまま）。
    def database_warnings
      behind = Heartbeat.database_behind
      return [] unless behind
      return [
        "database schema was behind at start (#{behind}): chat and outreach are stopped" \
          ' (run `rake migration:run` and restart)',
      ]
    end
  end
end
