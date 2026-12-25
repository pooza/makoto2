module Makoto
  # チャットの記録を読み書きする口（#510）。⚠ **判断はここに置かない**（→ `ChatGate`）。
  #
  # 🔴 **時刻はプロセスの地方時に寄せてから書く・比べる**（→ `local`）。⚠⚠ **SQLite には時差を持たない
  # 壁時計の文字列で入り、読むときは地方時として解釈される**ので、**`+09:00` の時刻を UTC のプロセスで
  # 書くと 9 時間ずれる**（PR #587 の CI で踏んだ・手元は JST なので揃って見えた）。
  class ChatRepository
    def initialize(db = Database.connection)
      @db = db
    end

    def events
      return @db[:chat_event]
    end

    def penalties
      return @db[:chat_penalty]
    end

    # @param status_id [String, nil] どの投稿に対してか（#780）。⚠ 入れるのは `outreach_try` だけ
    def record(account_id, acct, kind, at = Time.now, status_id: nil)
      return events.insert(account_id: account_id.to_s, acct: acct.to_s, kind: kind.to_s,
        at: local(at), status_id: status_id&.to_s)
    end

    # その投稿に `kind` を記録したことがあるか（#780）。⚠ 期間を問わない。
    def recorded_status?(kind, status_id)
      return !events.where(kind: kind.to_s, status_id: status_id.to_s).empty?
    end

    # `since` より後に、その相手へ `kind` を返した回数。⚠ `account_id` が nil なら全員。
    def count(kind, since, account_id: nil)
      from = local(since)
      records = events.where(kind: kind.to_s).where {at > from}
      records = records.where(account_id: account_id.to_s) if account_id
      return records.count
    end

    def penalty(account_id)
      return penalties.where(account_id: account_id.to_s).first
    end

    def save_penalty(account_id, values)
      key = account_id.to_s
      values = values.to_h {|name, value| [name, value.is_a?(Time) ? local(value) : value]}
      if penalty(key)
        penalties.where(account_id: key).update(values)
      else
        penalties.insert(values.merge(account_id: key))
      end
      return penalty(key)
    end

    # ⚠ **行ごと消す**（印の回数も 0 に戻る）。オーナーが「間違いだった」と判断したとき。
    def forgive(account_id)
      return penalties.where(account_id: account_id.to_s).delete
    end

    def threads
      return @db[:chat_thread]
    end

    # その相手との、その会話にはもう返事をしない（#18）。⚠ **先に閉じた理由を上書きしない。**
    #
    # 🔴 **鍵は根と相手の組**（v1.0.0 のリリース前レビューの赤）。⚠⚠ 根はたいてい MAKOTO の定時投稿なので、
    # 根だけで閉じると、1 人が舞台裏を訊いただけで、同じ投稿に返信した全員への返事が止まる。
    def close_thread(root_id, account_id, reason, at = Time.now)
      return nil if closed_thread?(root_id, account_id)
      return threads.insert(root_id: root_id.to_s, account_id: account_id.to_s, reason: reason.to_s,
        closed_at: local(at))
    end

    def closed_thread?(root_id, account_id)
      return !threads.where(root_id: root_id.to_s, account_id: account_id.to_s).empty?
    end

    # 会話を打ち切ったことのある相手か（→ `OutreachCandidates`）。⚠ 期間は問わない。
    def closed_account?(account_id)
      return !threads.where(account_id: account_id.to_s).empty?
    end

    def blocks
      return @db[:chat_block]
    end

    def block(account_id, acct, note: nil, at: Time.now)
      key = account_id.to_s
      return nil if blocked(key)
      return blocks.insert(account_id: key, acct: acct.to_s.delete_prefix('@'), note: note,
        blocked_at: local(at))
    end

    # 載っていれば行、無ければ nil。
    def blocked(account_id)
      return blocks.where(account_id: account_id.to_s).first
    end

    def find_block_by_acct(acct)
      return blocks.where(acct: acct.to_s.delete_prefix('@')).first
    end

    def unblock(account_id)
      return blocks.where(account_id: account_id.to_s).delete
    end

    def all_blocks
      return blocks.reverse(:blocked_at).all
    end

    # こちらから話しかけない相手（#782）。
    def optouts
      return @db[:chat_outreach_optout]
    end

    # ⚠ もう載っていれば何もしない（最初に頼まれた時刻を残す）。
    def opt_out(account_id, acct, at: Time.now)
      key = account_id.to_s
      return nil if opted_out(key)
      return optouts.insert(account_id: key, acct: acct.to_s.delete_prefix('@'),
        opted_out_at: local(at))
    end

    # 載っていれば行、無ければ nil。
    def opted_out(account_id)
      return optouts.where(account_id: account_id.to_s).first
    end

    def find_optout_by_acct(acct)
      return optouts.where(acct: acct.to_s.delete_prefix('@')).first
    end

    def opt_in(account_id)
      return optouts.where(account_id: account_id.to_s).delete
    end

    def all_optouts
      return optouts.reverse(:opted_out_at).all
    end

    def find_penalty_by_acct(acct)
      return penalties.where(acct: acct.to_s.delete_prefix('@')).first
    end

    def all_penalties
      return penalties.reverse(:marked_at).all
    end

    private

    def local(time)
      return time.is_a?(Time) ? time.getlocal : time
    end
  end
end
