module Makoto
  # 「そちらから話しかけないで」と頼まれたときの扱い（#782・印 `leave_alone` → `ChatResponder`）。
  #
  # - 🔴 **以後、こちらからは話しかけない**（`OutreachCandidates` が落とす）。⚠ **返事は続ける**・ペナルティではない
  # - 🔴 **返事は決まった文に差し替える**（正本は makoto-scripts の `chat.yaml`）。何が止まって何が続くかを、毎回同じに伝える。
  #   ⚠ 原稿が無ければ、LLM の返事をそのまま返す（頼みを受け取ったことを、黙って済ませない）
  # - ⚠ 戻すのはオーナーの CLI だけ（`makoto outreach on ACCT`）
  #
  # ⚠ `pick` / `gate` / `done` / `post_reply` / `repository` は取り込む側のもの。
  module ChatOptOut
    OPT_OUT_MARK = 'leave_alone'.freeze
    OPT_OUT_NOTICE_TYPE = 'chat_leave_alone'.freeze

    private

    # 🔴 **記録を先にする** — 実況の窓の締め切りや投稿の失敗で返せなくても、頼みは守る。
    def opt_out(reply, thread, notification, received_at)
      account, status = notification.values_at('account', 'status')
      repository.opt_out(account['id'], account['acct'])
      return done(:late_in_window, notification, marks: reply.marks) if gate.late?(received_at)
      # ⚠ 運営を名乗った相手には、いつもどおり何も返さない（#510）。
      body = pick(OPT_OUT_NOTICE_TYPE) || reply.text unless reply.marks.include?('impersonate')
      return done(:no_reply, notification, marks: reply.marks) if body.to_s.strip.empty?
      post_reply(account, status, body, thread)
      return done(:leave_alone, notification, marks: reply.marks)
    end
  end
end
