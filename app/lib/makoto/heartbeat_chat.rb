module Makoto
  # チャットボット（#18）の痕跡。⚠ **`Heartbeat` の `class << self` から `include` している**ので、
  # `update` / `stored` / `parse_time` はあちらのもの（→ `HeartbeatStream` と同じ形）。
  #
  # 🔴 **LLM の API キーが通らなくなったことを `makoto status` に出す**（2026-11-08・オーナー）。
  # ⚠⚠ **チャットボットは失敗したら黙る**ので、**キーの期限切れは外から何も起きていないように見える。**
  # ⚠ 次に 1 回通れば消える。
  module HeartbeatChat
    def record_chat_auth_failure(now: nil)
      return update do |record|
        record.merge(chat_auth_failed_at: (now || Time.now).getutc.iso8601)
      end
    end

    # ⚠ **書いてあるときだけ書き直す**（返事のたびに鍵を取りに行かない）。
    def clear_chat_auth_failure
      return nil unless stored.key?(:chat_auth_failed_at)
      return update {|record| record.except(:chat_auth_failed_at)}
    end

    def chat_auth_failed_at
      return parse_time(stored[:chat_auth_failed_at])
    end

    # 🔴 **認証以外の失敗が続いていること**（#611）。⚠⚠ 残高切れの 400・モデル名の誤りの 404・タイムアウトは、
    # 1 通ごとに Sentry へ出るだけで、`makoto status` には出なかった。⚠ 1 回通れば消える。
    def record_chat_failure(now: nil)
      return update do |record|
        record.merge(
          chat_failures: record[:chat_failures].to_i + 1,
          chat_failed_since: record[:chat_failed_since] || (now || Time.now).getutc.iso8601,
        )
      end
    end

    def chat_failures
      return stored[:chat_failures].to_i
    end

    def chat_failed_since
      return parse_time(stored[:chat_failed_since])
    end

    # ⚠ **書いてあるときだけ書き直す**（返事のたびに鍵を取りに行かない）。
    def clear_chat_failures
      keys = [:chat_auth_failed_at, :chat_failures, :chat_failed_since]
      return nil unless keys.any? {|key| stored.key?(key)}
      return update {|record| record.except(*keys)}
    end

    # 🔴 **フォロワーの一覧が一度も引けていないこと**（#611）。⚠⚠ その間、門は全員に黙る（`followers_unknown`）。
    # ⚠ 引けたら消える。⚠ 前の一覧があるときの失敗は書かない（前の一覧で答えられる）。
    def record_followers_unloaded(now: nil)
      return update do |record|
        record.merge(followers_unloaded_since: record[:followers_unloaded_since] ||
          (now || Time.now).getutc.iso8601)
      end
    end

    # 🔴 **一覧が古すぎて、こちらから話しかけるのをやめていること**（#839 → `FollowerRoster#include_recent?`）。⚠ 引けたら消える。
    # ⚠ **まだ書いていないときだけ書く**（候補の数だけ呼ばれる）。
    def record_followers_outdated(now: nil)
      return nil if stored.key?(:followers_outdated_since)
      return update do |record|
        record.merge(followers_outdated_since: (now || Time.now).getutc.iso8601)
      end
    end

    def followers_outdated_since
      return parse_time(stored[:followers_outdated_since])
    end

    # ⚠ **書いてあるときだけ書き直す。**
    def clear_followers_failures
      keys = [:followers_unloaded_since, :followers_outdated_since]
      return nil unless keys.any? {|key| stored.key?(key)}
      return update {|record| record.except(*keys)}
    end

    def followers_unloaded_since
      return parse_time(stored[:followers_unloaded_since])
    end

    # 🔴 **チャットの記憶（自分の投稿）が引けないこと**（#680 の B4）。⚠ 引けたら消える。
    # ⚠ **続けて引けなかった回数も数える**（`makoto status` は `Health::CHAT_MEMORY_FAILURE_LIMIT` 回からだけ言う・#701）—
    # Mastodon の再起動の最中に 1 通来ただけで、次のメンションまで（夜なら数時間）warning が残っていた。
    def record_chat_memory_unavailable(now: nil)
      return update do |record|
        since = record[:chat_memory_unavailable_since] || (now || Time.now).getutc.iso8601
        failures = record[:chat_memory_failures].to_i + 1
        record.merge(chat_memory_unavailable_since: since, chat_memory_failures: failures)
      end
    end

    # ⚠ **書いてあるときだけ書き直す**（返事のたびに鍵を取りに行かない）。
    def clear_chat_memory_unavailable
      keys = [:chat_memory_unavailable_since, :chat_memory_failures]
      return nil unless keys.any? {|key| stored.key?(key)}
      return update {|record| record.except(*keys)}
    end

    def chat_memory_failures
      return stored[:chat_memory_failures].to_i
    end

    def chat_memory_unavailable_since
      return parse_time(stored[:chat_memory_unavailable_since])
    end

    # 🔴 **自分から話しかける側の見回りが、続けて落ちていること**（v1.6.0 のリリース前レビュー）。⚠ 1 回回れば消える。
    # ⚠⚠ もともと 1 日 0〜1 回しか話しかけないので、痕跡が無いと「候補が無い」と「壊れている」を見分けられない。
    # @return [Integer] 続けて落ちた回数
    def record_outreach_failure(now: nil)
      update do |record|
        record.merge(
          outreach_failures: record[:outreach_failures].to_i + 1,
          outreach_failed_since: record[:outreach_failed_since] || (now || Time.now).getutc.iso8601,
        )
      end
      return outreach_failures
    end

    # ⚠ **書いてあるときだけ書き直す。**
    def clear_outreach_failures
      keys = [:outreach_failures, :outreach_failed_since]
      return nil unless keys.any? {|key| stored.key?(key)}
      return update {|record| record.except(*keys)}
    end

    def outreach_failures
      return stored[:outreach_failures].to_i
    end

    def outreach_failed_since
      return parse_time(stored[:outreach_failed_since])
    end

    # 起き上がったときに DB の版が古かったこと（#839）。⚠ **毎回書き直す**（古くなければ消す）。
    def record_database_behind(behind)
      return update do |record|
        record.except(:database_behind).merge({database_behind: behind}.compact)
      end
    end

    def database_behind
      return stored[:database_behind]
    end

    # 🔴 **外すフォローが歯止めを超えて止まっていること**（#614）。⚠ 歯止めの内に戻るか、人が通したら消える。
    def record_follow_over_limit(count, limit, now: nil)
      return update do |record|
        since = record.dig(:follow_over_limit, :since) || (now || Time.now).getutc.iso8601
        record.merge(follow_over_limit: {count:, limit:, since:})
      end
    end

    def clear_follow_over_limit
      return nil unless stored.key?(:follow_over_limit)
      return update {|record| record.except(:follow_over_limit)}
    end

    # 🔴 **承認待ちのフォロー**（#606・PR #632 の Codex の P2）。⚠ 再起動をまたぎ、CLI からも見えるように。
    def record_follow_requested(ids)
      return update {|record| record.merge(follow_requested: Array(ids).map(&:to_s))}
    end

    def follow_requested
      return Array(stored[:follow_requested]).map(&:to_s)
    end

    # 🔴 **フォロー返しを断った相手**（v1.0.2 のリリース前レビューの赤）。⚠ 送り直さないために、再起動をまたいで覚える。
    def record_follow_declined(ids)
      return update {|record| record.merge(follow_declined: Array(ids).map(&:to_s))}
    end

    def follow_declined
      return Array(stored[:follow_declined]).map(&:to_s)
    end

    # @return [Hash, nil] `{count:, limit:, since: Time}`
    def follow_over_limit
      found = stored[:follow_over_limit]
      return nil unless found.is_a?(Hash)
      return found.merge(since: parse_time(found[:since]))
    end

    # 死んでいる別スレッドの名前（#611）。⚠ tick ごとに書き直す（→ `Scheduler#record_tick`）。
    def dead_threads
      return Array(stored[:dead_threads]).map(&:to_s)
    end
  end
end
