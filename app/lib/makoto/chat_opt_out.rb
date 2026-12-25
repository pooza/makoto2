module Makoto
  # 「そちらから話しかけないで」と頼まれたときの扱い（#782・印 `leave_alone` → `ChatResponder`）。
  #
  # - 🔴 **以後、こちらからは話しかけない**（`OutreachCandidates` が落とす）。⚠ **返事は続ける**・ペナルティではない
  # - 🔴 **返事は決まった文に差し替える**（正本は makoto-scripts の `chat.yaml`）。何が止まって何が続くかを、毎回同じに伝える。
  #   ⚠ 原稿が無ければ、LLM の返事をそのまま返す（頼みを受け取ったことを、黙って済ませない）
  # - 🔴 **モデルが読まなかった 1 通は、言葉だけで聞き分ける**（v1.6.0 のリリース前レビュー）。⚠⚠ 印はモデルの返事からしか取れないので、
  #   打ち切った会話・ペナルティ中・上限の後・モデルの失敗・古すぎるメンションでは、頼みが消えて後でまた話しかけていた。
  #   ⚠ 返事はしない（黙ると決めた場面のまま）。取り違えても、こちらから話しかけなくなるだけ
  # - ⚠ 戻すのはオーナーの CLI だけ（`makoto outreach on ACCT`）
  #
  # ⚠ `pick` / `gate` / `done` / `post_reply` / `repository` は取り込む側のもの。
  module ChatOptOut
    OPT_OUT_MARK = 'leave_alone'.freeze
    OPT_OUT_NOTICE_TYPE = 'chat_leave_alone'.freeze

    # モデルが読んだか、頼みの相手ではないもの（→ `ChatResponder#handle`）。
    HEARD_RESULTS = [:respond, :no_reply, :leave_alone, :own, :unreadable, :duplicate, :bot].freeze
    CALL_WORDS = /(?:話し?|はなし)(?:を)?(?:掛け|かけ)|声(?:を)?(?:掛け|かけ)/
    STOP_WORDS = /ないで|なくて|るな|んな|(?:やめ|止め|控え|遠慮)/
    OPT_OUT_PATTERN = /(?:#{CALL_WORDS})[^。！？!?\n]{0,12}(?:#{STOP_WORDS})/

    # 言葉だけで頼みを聞き分けて、記録する。⚠ **例外を上げない**（`ChatResponder#handle` の後始末と受信の側から呼ばれる）。
    def keep_opt_out(notification)
      account, status = notification.values_at('account', 'status')
      return nil unless account.is_a?(Hash) && status.is_a?(Hash)
      return nil unless ChatThread.text_of(status).match?(OPT_OUT_PATTERN)
      repository.opt_out(account['id'], account['acct'])
      logger.info(chat: 'opt_out', message: 'kept by words', notification_id: notification['id'])
      return nil
    rescue => e
      logger.error(chat: 'opt_out', error: e)
      report_error(e, chat: 'opt_out')
      return nil
    end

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
