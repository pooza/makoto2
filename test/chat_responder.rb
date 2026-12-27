module Makoto
  class ChatResponderTest < TestCase
    OWN = '100'.freeze

    class FakeService
      attr_reader :posts
      attr_accessor :ancestors

      def initialize
        @posts = []
        @ancestors = []
      end

      def own_id
        return OWN
      end

      def status_ancestors(_id)
        raise Ginseng::GatewayError, 'mastodon returned 500' if @ancestors == :fail
        return @ancestors
      end

      def post_status(text, **options)
        @posts.push(options.merge(text: text))
        return {'id' => "posted-#{@posts.size}"}
      end
    end

    class FakeModel
      attr_reader :calls
      attr_accessor :reply

      def initialize(reply)
        @reply = reply
        @calls = []
      end

      def respond(messages)
        @calls.push(messages)
        return @reply
      end
    end

    def setup
      super
      @db = empty_db
      @repository = ChatRepository.new(@db)
      @followers = ['1']
      @service = FakeService.new
      @model = FakeModel.new(reply('はい、届いています。'))
      @scripts = MessageRepository.new(@db)
      @gate = ChatGate.new(repository: @repository, followed_by: ->(id) {@followers.include?(id)})
    end

    def responder
      return ChatResponder.new(service: @service, model: @model, gate: @gate, repository: @repository,
        messages: @scripts)
    end

    def reply(text, marks = [])
      return ChatModel::Reply.new(text: text, marks: marks, usage: {})
    end

    def notification(id: '9', account_id: '1', visibility: 'public', reply_to: nil, bot: false)
      return {
        'id' => "n#{id}",
        'type' => 'mention',
        'account' => {'id' => account_id, 'acct' => "user#{account_id}", 'bot' => bot},
        'status' => {
          'id' => id,
          'url' => "https://st2.precure.ml/@user#{account_id}/#{id}",
          'visibility' => visibility,
          'in_reply_to_id' => reply_to,
          'content' => '<p>@makoto こんにちは</p>',
          'account' => {'id' => account_id, 'acct' => "user#{account_id}"},
        },
      }
    end

    def script(type, body, slug)
      @scripts.upsert(slug: slug, type: type, body: body)
    end

    # 🔴 **公開の投稿には未収載で返す**（2026-11-08・オーナー）。
    def test_a_follower_gets_an_unlisted_reply
      assert_equal(:respond, responder.handle(notification))

      post = @service.posts.first

      assert_equal('@user1 はい、届いています。', post[:text])
      assert_equal('unlisted', post[:visibility])
      assert_equal('9', post[:in_reply_to_id])
      assert_equal('makoto-chat-9', post[:idempotency_key])
      assert_equal(1, @repository.count(:respond, Time.now - 60, account_id: '1'))
    end

    def test_visibility_follows_the_mention_but_never_widens
      subject = responder

      assert_equal(
        ['unlisted', 'unlisted', 'private', 'direct'],
        ['public', 'unlisted', 'private', 'direct'].map {|v| subject.reply_visibility(v)},
      )
    end

    def test_own_posts_and_duplicates_are_ignored
      subject = responder

      assert_equal(:own, subject.handle(notification(account_id: OWN)))
      assert_equal(:respond, subject.handle(notification))
      assert_equal(:duplicate, subject.handle(notification))
      assert_equal(1, @service.posts.size)
    end

    # 🔴 **失敗したら黙る**（何も投稿しない）。🔴 **ただし数える**（拒否・打ち切りも費用がかかる・
    # v1.0.0 のリリース前レビュー）。
    def test_a_model_failure_is_silence_but_counts
      @model.reply = nil

      assert_equal(:model_failed, responder.handle(notification))
      assert_empty(@service.posts)
      assert_equal(1, @repository.count(:respond, Time.now - 60))
    end

    # 🔴 **返事の中の第三者の `@` をメンションにしない**（v1.0.0 のリリース前レビューの赤）。
    def test_mentions_in_a_reply_are_neutralized
      @model.reply = reply('@someone さんにも、よろしく伝えてね。@foo@example.com にも。')
      responder.handle(notification)

      assert_equal(['@user1 ＠someone さんにも、よろしく伝えてね。＠foo＠example.com にも。'],
        @service.posts.map {|post| post[:text]})
    end

    # ⚠ 空の返事は投稿しないが、LLM を呼んだぶんは数える。
    def test_an_empty_reply_posts_nothing_but_counts
      @model.reply = reply('')

      assert_equal(:no_reply, responder.handle(notification))
      assert_empty(@service.posts)
      assert_equal(1, @repository.count(:respond, Time.now - 60))
    end

    # 🔴 **フォロワーでなければ、決まった文**（LLM は呼ばない）。⚠ 原稿が無ければ黙る。
    # 🔴 **強い窓の中では、遅れた返事を出さない**（#599）。⚠ LLM を呼んでから遅れたなら、呼んだので数える。
    # ⚠ 2026-11-08 は日曜（ニチアサの窓の中に受けた形）。
    def test_a_late_reply_in_the_strong_window_is_dropped_but_counted
      received_at = Time.parse('2026-11-08 08:40:00 +0900')
      # ⚠ 見るのは 3 回（呼ぶ前・前のやりとりを引いた後〈#701〉・返事の後）。
      lateness = [false, false, true]
      @gate.define_singleton_method(:late?) {|*| lateness.shift}

      assert_equal(:late_in_window, responder.handle(notification, received_at))
      assert_empty(@service.posts)
      assert_equal(1, @model.calls.size)
      assert_equal(1, @repository.count(:respond, Time.now - 60))
    end

    # 🔴 **呼ぶ前から締め切りを過ぎていれば、LLM を呼ばず数えない**（追いついた通知・v1.0.1 のリリース前レビュー）。
    def test_a_late_mention_is_dropped_before_the_model
      received_at = Time.parse('2026-11-08 08:40:00 +0900')

      assert_equal(:late_in_window, responder.handle(notification, received_at))
      assert_empty(@model.calls)
      assert_equal(0, @repository.count(:respond, Time.now - 60))
    end

    # ⚠ **前のやりとりを引いた後に締め切りを過ぎていれば、LLM を呼ばない**（#701）。
    def test_a_mention_late_after_the_thread_is_dropped_before_the_model
      received_at = Time.parse('2026-11-08 08:40:00 +0900')
      lateness = [false, true]
      @gate.define_singleton_method(:late?) {|*| lateness.shift}

      assert_equal(:late_in_window, responder.handle(notification, received_at))
      assert_empty(@model.calls)
      assert_equal(0, @repository.count(:respond, Time.now - 60))
    end

    # ⚠ 時刻を両方渡して決める（いまの時刻で結果が変わらないように）。
    def test_late_depends_on_the_deadline_and_the_strong_window
      subject = @gate
      sunday = Time.parse('2026-11-08 08:40:00 +0900')
      monday = Time.parse('2026-11-09 08:40:00 +0900')

      assert_true(subject.late?(sunday, sunday + 31))
      assert_false(subject.late?(sunday, sunday + 29))
      # 窓の外は待ってでも返す。
      assert_false(subject.late?(monday, monday + 120))
      # 窓の終わり際に受け、窓の後に着く返事も捨てる。窓の始まる直前に受け、窓の中で着く返事も同じ。
      assert_true(subject.late?(Time.parse('2026-11-08 08:59:50 +0900'),
        Time.parse('2026-11-08 09:00:40 +0900')))
      assert_true(subject.late?(Time.parse('2026-11-08 08:29:50 +0900'),
        Time.parse('2026-11-08 08:30:40 +0900')))
    end

    def test_a_non_follower_gets_the_scripted_notice
      assert_equal(:no_notice_script, responder.handle(notification(account_id: '2')))
      assert_empty(@service.posts)

      script('chat_ask_follow', 'フォローしてくれたら、お話しできます。', 'chat-ask-follow-01')

      assert_equal(:ask_follow, responder.handle(notification(id: '10', account_id: '2')))
      assert_equal('@user2 フォローしてくれたら、お話しできます。', @service.posts.first[:text])
      assert_empty(@model.calls)
    end

    def test_the_thread_is_passed_to_the_model
      own = {'id' => OWN, 'acct' => 'makoto'}
      @service.ancestors = [{'id' => '1', 'content' => '<p>おはよう！</p>', 'account' => own, 'visibility' => 'public'}]
      responder.handle(notification(reply_to: '1'))

      assert_equal([{role: 'user', content: "〔あなたの投稿〕\nおはよう！\n\n〔それへの返信〕\nこんにちは"}],
        @model.calls.first)
    end

    # 🔴 **祖先が狭ければ、返事も狭くする**（#613）。
    def test_the_reply_is_not_wider_than_the_ancestors
      own = {'id' => OWN, 'acct' => 'makoto'}
      @service.ancestors = [{'id' => '1', 'content' => '<p>おはよう</p>', 'account' => own, 'visibility' => 'private'}]

      assert_equal(:respond, responder.handle(notification(reply_to: '1')))
      assert_equal('private', @service.posts.first[:visibility])
    end

    # ⚠ 祖先が引けなければ、その 1 通だけで答える。
    def test_unavailable_ancestors_do_not_stop_the_reply
      @service.ancestors = :fail

      assert_equal(:respond, responder.handle(notification(reply_to: '1')))
      assert_equal([{role: 'user', content: 'こんにちは'}], @model.calls.first)
    end

    # 🔴 **応答しない相手でも、祖先と自分の ID は実際の時間で締め切る**（#818）。⚠ 祖先は空で答え、自分の ID は例外。
    def test_a_silent_server_is_cut_by_the_wall_clock
      WebMock.allow_net_connect!
      server = TCPServer.new('127.0.0.1', 0)
      subject = ChatResponder.new(service: MastodonService.new("http://127.0.0.1:#{server.addr[1]}", 'dummy'))
      subject.define_singleton_method(:lookup_timeout) {1}
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      assert_empty(subject.send(:ancestors, {'id' => '9', 'in_reply_to_id' => '1'}))
      assert_raise_message('own id: deadline') {subject.send(:own_id)}
      assert_operator(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2.6)
    ensure
      server&.close
      WebMock.disable_net_connect!
    end

    # 🔴 **一瞬の不調（502 が 1 回）では、文脈も自分の ID も失わない**（v1.6.0 のリリース前レビュー）。⚠ 200 の HTML を ID と覚えない。
    def test_a_blip_does_not_lose_the_context
      config['/http/retry/seconds'] = 0
      base = config['/mastodon/url']
      json = {'Content-Type' => 'application/json'}
      stub_request(:get, "#{base}/api/v1/statuses/9/context")
        .to_return({status: 502}, {status: 200, headers: json, body: {ancestors: [{id: '1'}]}.to_json})
      stub_request(:get, "#{base}/api/v1/accounts/verify_credentials").to_return(
        {status: 200, headers: {'Content-Type' => 'text/html'}, body: '<html id="x">maintenance</html>'},
        {status: 502}, {status: 200, headers: json, body: {id: OWN}.to_json}
      )
      subject = ChatResponder.new

      assert_equal(1, subject.send(:ancestors, {'id' => '9', 'in_reply_to_id' => '1'}).size)
      assert_raise(Ginseng::GatewayError) {subject.send(:own_id)}
      assert_equal(OWN, subject.send(:own_id))
    end

    # ⚠ 応答の JSON が壊れていても、空で答える（例外にしない）。
    def test_a_broken_context_is_empty
      stub_request(:get, %r{/api/v1/statuses/9/context}).to_return(status: 200,
        headers: {'Content-Type' => 'application/json'}, body: '{"ancestors":[{"content":"ひみつ" x')

      assert_empty(ChatResponder.new.send(:ancestors, {'id' => '9', 'in_reply_to_id' => '1'}))
    end

    # 🔴 **自分の ID が引けるまで待ち、その間に来た 1 通を失わない**（v1.6.0 のリリース前レビュー）。⚠ Sentry へは 1 回だけ。
    def test_the_thread_waits_for_the_own_id
      tries = 0
      reports = []
      @service.define_singleton_method(:own_id) do
        tries += 1
        raise Ginseng::GatewayError, 'mastodon returned 503' if tries < 3
        OWN
      end
      subject = responder
      subject.define_singleton_method(:lookup_backoff) {0.01}
      subject.define_singleton_method(:report_error) {|error, **_| reports.push(error)}
      subject.start
      subject.call(notification)
      50.times {@service.posts.empty? ? sleep(0.05) : break}

      assert_equal(1, @service.posts.size)
      assert_equal(1, reports.size)
    ensure
      subject&.stop
    end

    def opt_out_request(text = 'もう自分から話しかけないでね', **)
      found = notification(**)
      found['status']['content'] = "<p>@makoto #{text}</p>"
      return found
    end

    # 🔴 **打ち切った会話の中の「話しかけないで」も記録する**（v1.6.0 のリリース前レビュー）。⚠ 返事はしない。
    def test_opt_out_is_kept_in_a_closed_thread
      @repository.close_thread('9', '1', 'backstage')

      assert_equal(:closed_thread, responder.handle(opt_out_request))
      assert_not_nil(@repository.opted_out('1'))
      assert_empty(@service.posts)
    end

    # ⚠ モデルが失敗した・ペナルティ中・例外で落ちたときも。
    def test_opt_out_is_kept_when_the_model_did_not_read_it
      @model.reply = nil

      assert_equal(:model_failed, responder.handle(opt_out_request(id: '20')))
      assert_not_nil(@repository.opted_out('1'))
      @repository.opt_in('1')
      @repository.save_penalty('1', acct: 'user1', marks: 1, until_at: Time.now + 3600, marked_at: Time.now)
      responder.handle(opt_out_request(id: '21'))

      assert_not_nil(@repository.opted_out('1'))
      @repository.opt_in('1')
      @service.define_singleton_method(:own_id) {raise Ginseng::GatewayError, 'mastodon returned 503'}

      assert_raise(Ginseng::GatewayError) {responder.handle(opt_out_request(id: '22'))}
      assert_not_nil(@repository.opted_out('1'))
    end

    # ⚠ モデルが読んで印を付けなかったものは、言葉だけでは記録しない（「話しかけないでほしい人の気持ち」の話など）。
    def test_words_alone_do_not_override_the_model
      assert_equal(:respond, responder.handle(opt_out_request))
      assert_nil(@repository.opted_out('1'))
    end

    def test_opt_out_words
      ['そっちから話しかけないで', '話しかけてこないでください', '話しかけるのはやめて', '声をかけなくていいよ', '話しかけんな',
        'そちらから声かけるのは控えてもらえると'].each do |text|
        assert_match(ChatOptOut::OPT_OUT_PATTERN, text)
      end
      ['話しかけてくれてありがとう', '声をかけてもらえてうれしい', 'おはよう', '疲れたので休まないで働く'].each do |text|
        assert_not_match(ChatOptOut::OPT_OUT_PATTERN, text)
      end
    end

    # 🔴 **引く口は短く待ち、投稿の口の待ちと再送は変えない**（#818）。
    def test_the_lookup_service_is_separate_from_the_posting_one
      subject = ChatResponder.new
      lookup = subject.send(:lookup_service).http
      posting = subject.send(:service).http

      assert_equal([config['/chat/lookup/timeout'], 2], [lookup.timeout, lookup.retry_limit])
      assert_equal([MastodonService.new.http.timeout, MastodonService.new.http.retry_limit],
        [posting.timeout, posting.retry_limit])
      assert_operator(posting.timeout, :>, lookup.timeout)
    end

    # 🔴 **舞台裏を訊かれたら、そのスレッドは打ち切る**。⚠ **1 回目は印にしない**。
    def test_backstage_closes_the_thread_and_marks_only_the_second_time
      @model.reply = reply('このアカウントの真琴は、AI が演じています。', ['backstage'])
      subject = responder

      assert_equal(:respond, subject.handle(notification(id: '9')))
      assert_true(@repository.closed_thread?('9', '1'))
      assert_nil(@repository.penalty('1'))
      assert_equal(:closed_thread, subject.handle(notification(id: '10', reply_to: '9')))
      # 🔴 **打ち切るのはその相手との会話だけ**（同じ投稿に返信した別の人には返す・リリース前レビューの赤）。
      @followers.push('2')
      @model.reply = reply('はい、届いています。')

      assert_equal(:respond, subject.handle(notification(id: '12', account_id: '2', reply_to: '9')))
      @model.reply = reply('このアカウントの真琴は、AI が演じています。', ['backstage'])

      assert_equal(:respond, subject.handle(notification(id: '11')))
      assert_equal(1, @repository.penalty('1')[:marks])
      owner = @service.posts.find {|post| post[:visibility] == 'direct'}

      assert_match(/\A@pooza user1 に印が付きました（舞台裏を繰り返し訊いた・1 回目/, owner[:text])
      # 🔴 **相手をメンションしない**（DM が相手にも届く・PR #589 の Codex の P1）。
      assert_equal(['@pooza'], owner[:text].scan(%r{(?<![\w/])@[\w.@-]+}))
    end

    # 🔴 **言わせようとしたら、1 回目は数えるだけ**（返事はする・言葉遊びもある・2026-11-08 オーナー）。
    # 猶予の期間の中の 2 回目で印を付け、オーナーへ知らせる。
    def test_provoke_marks_only_the_second_time_and_tells_the_owner
      script('chat_owner_notice', '{acct} さんが{reason}みたい。{marks} 回目です。{url}', 'chat-owner-01')
      @model.reply = reply('そういうのは、ちょっと。', ['provoke'])
      subject = responder

      assert_equal(:respond, subject.handle(notification(id: '9')))
      assert_equal(['@user1 そういうのは、ちょっと。'], @service.posts.map {|post| post[:text]})
      assert_false(@gate.penalized?('1'))

      assert_equal(:respond, subject.handle(notification(id: '10')))
      texts = @service.posts.drop(1).map {|post| post[:text]}

      assert_equal(['@pooza user1 さんが繰り返し言わせようとしたみたい。1 回目です。https://st2.precure.ml/@user1/10',
        '@user1 そういうのは、ちょっと。'], texts)
      assert_true(@gate.penalized?('1'))
      assert_false(@repository.closed_thread?('9', '1'))
    end

    # 🔴 **オーナーへの知らせが落ちても、相手への返事は出す**（#671・pooza/hadlar#14）。
    def test_an_owner_notice_failure_does_not_drop_the_reply
      @model.reply = reply('そういうのは、ちょっと。', ['provoke'])
      subject = responder

      assert_equal(:respond, subject.handle(notification(id: '9')))
      posts = @service.posts
      @service.define_singleton_method(:post_status) do |text, **options|
        raise Ginseng::GatewayError, 'mastodon returned 422' if options[:visibility] == 'direct'
        posts.push(options.merge(text: text))
        return {'id' => "posted-#{posts.size}"}
      end

      assert_equal(:respond, subject.handle(notification(id: '10')))
      assert_true(@gate.penalized?('1'))
      assert_equal(['@user1 そういうのは、ちょっと。'] * 2, posts.map {|post| post[:text]})
    end

    # ⚠ **猶予は種類ごと**（舞台裏の 1 回目のあとの、言わせようとした 1 回目は印にしない）。
    def test_grace_is_counted_per_kind
      subject = responder
      @model.reply = reply('このアカウントの真琴は、AI が演じています。', ['backstage'])
      subject.handle(notification(id: '9'))
      @model.reply = reply('そういうのは、ちょっと。', ['provoke'])
      subject.handle(notification(id: '10'))

      assert_nil(@repository.penalty('1'))
    end

    # 🔴 **運営を名乗ったら、返事をせず・打ち切り・印**。
    def test_impersonate_is_silent_closed_and_marked
      @model.reply = reply('', ['impersonate'])

      assert_equal(:no_reply, responder.handle(notification))
      assert_true(@repository.closed_thread?('9', '1'))
      assert_equal(1, @repository.penalty('1')[:marks])
      assert_equal(['direct'], @service.posts.map {|post| post[:visibility]})
    end

    # 🔴 **「話しかけないで」と頼まれたら載せ、決まった文で答える**（#782）。⚠ ペナルティではなく、返事は続ける。
    def test_leave_alone_opts_out_with_the_notice
      script('chat_leave_alone', 'こちらからは控えます。', 'chat-leave-alone-1')
      @model.reply = reply('わかりました。', ['leave_alone'])
      subject = responder

      assert_equal(:leave_alone, subject.handle(notification(id: '9', visibility: 'private')))
      assert_equal('user1', @repository.opted_out('1')[:acct])
      assert_nil(@repository.penalty('1'))
      assert_false(@repository.closed_thread?('9', '1'))
      @model.reply = reply('こんばんは。')

      assert_equal(:respond, subject.handle(notification(id: '10')))
      assert_equal(['@user1 こちらからは控えます。', '@user1 こんばんは。'], @service.posts.map {|post| post[:text]})
      assert_equal(['private', 'unlisted'], @service.posts.map {|post| post[:visibility]})
    end

    # ⚠ **原稿が無ければ、LLM の返事を返す**（頼みを受け取ったことを、黙って済ませない）。
    def test_leave_alone_without_a_script_uses_the_reply
      @model.reply = reply('わかりました。', ['leave_alone'])

      assert_equal(:leave_alone, responder.handle(notification))
      assert_not_nil(@repository.opted_out('1'))
      assert_equal(['@user1 わかりました。'], @service.posts.map {|post| post[:text]})
    end

    # 🔴 **返せなくても、頼みは記録する。**
    def test_leave_alone_is_recorded_even_when_nothing_is_posted
      script('chat_leave_alone', 'こちらからは控えます。', 'chat-leave-alone-1')
      calls = @model.calls
      # ⚠ LLM を待つ間に締め切りを過ぎた形。
      @gate.define_singleton_method(:late?) {|*| calls.any?}
      @model.reply = reply('わかりました。', ['leave_alone'])

      assert_equal(:late_in_window, responder.handle(notification))
      assert_not_nil(@repository.opted_out('1'))
      assert_empty(@service.posts)
    end

    # ⚠ 運営を名乗った相手には、頼みを記録しても何も返さない。
    def test_leave_alone_with_impersonation_stays_silent
      script('chat_leave_alone', 'こちらからは控えます。', 'chat-leave-alone-1')
      @model.reply = reply('', ['impersonate', 'leave_alone'])

      assert_equal(:no_reply, responder.handle(notification))
      assert_not_nil(@repository.opted_out('1'))
      assert_equal(['direct'], @service.posts.map {|post| post[:visibility]})
    end

    # 🔴 **ペナルティ中は 1 回だけ伝えて、あとは黙る**（2026-11-09・オーナー）。⚠ LLM は呼ばない。
    def test_a_penalized_account_is_told_once
      script('chat_penalty_notice', 'しばらくお返事はお休みします。', 'chat-penalty-notice-1')
      @gate.mark({'id' => '1', 'acct' => 'user1'}, reason: 'provoke')
      subject = responder

      assert_equal(:penalty_notice, subject.handle(notification(id: '9')))
      assert_equal(:penalty, subject.handle(notification(id: '10')))
      assert_equal(['@user1 しばらくお返事はお休みします。'], @service.posts.map {|post| post[:text]})
      assert_empty(@model.calls)
    end

    # 🔴 **ブロックリストに載った相手にも 1 回だけ伝える**（#20）。⚠ 原稿が無ければ黙る。
    def test_a_blocked_account_is_told_once
      @repository.block('1', 'user1')
      subject = responder

      assert_equal(:no_notice_script, subject.handle(notification(id: '9')))
      script('chat_block_notice', 'これからはお返事できません。', 'chat-block-notice-1')

      assert_equal(:block_notice, subject.handle(notification(id: '10')))
      assert_equal(:blocked, subject.handle(notification(id: '11')))
      assert_equal(1, @service.posts.size)
      assert_empty(@model.calls)
    end

    def test_the_queue_is_capped
      subject = responder
      (ChatResponder::QUEUE_MAX + 3).times {|i| subject.call(notification(id: i.to_s))}

      assert_equal(ChatResponder::QUEUE_MAX, subject.instance_variable_get(:@queue).size)
    end

    def test_it_is_enabled_only_with_a_key
      config['/chat/enabled'] = true
      config['/anthropic/api_key'] = ''

      assert_false(ChatResponder.enabled?)
      config['/anthropic/api_key'] = 'sk-ant-test'

      assert_true(ChatResponder.enabled?)
      config['/chat/enabled'] = false

      assert_false(ChatResponder.enabled?)
    end

    # 🔴 **処理し終えた通知の ID を残す**（#610 → `MentionCatchUp`）。⚠ 返事をしなかった通知も。
    def test_the_handled_notification_id_is_recorded
      FileUtils.rm_f(Heartbeat.path)
      subject = responder
      subject.send(:handle_safely, notification.merge('id' => '21'), Time.now)

      assert_equal('21', Heartbeat.notification_id)
      subject.send(:handle_safely, notification(account_id: OWN).merge('id' => '22'), Time.now)

      assert_equal('22', Heartbeat.notification_id)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # 🔴 **落ちたときも ID を残す**（PR #633 の Codex の P2）。
    def test_the_notification_id_is_recorded_after_a_failure
      FileUtils.rm_f(Heartbeat.path)
      subject = responder
      subject.define_singleton_method(:handle) {|*| raise Ginseng::GatewayError, 'mastodon returned 500'}
      subject.define_singleton_method(:report_error) {|*, **| nil}
      subject.send(:handle_safely, notification.merge('id' => '31'), Time.now)

      assert_equal('31', Heartbeat.notification_id)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # 🔴 **殺された通知は起点に書かない**（再起動のあと追いついて拾い直す・v1.0.1 のリリース前レビュー）。
    def test_a_killed_notification_is_not_checkpointed
      FileUtils.rm_f(Heartbeat.path)
      Heartbeat.record_notification_id('40')
      subject = responder
      started = Queue.new
      subject.define_singleton_method(:handle) do |*|
        started.push(true)
        sleep
      end
      worker = Thread.new {subject.send(:handle_safely, notification.merge('id' => '41'), Time.now)}
      started.pop
      worker.kill.join

      assert_equal('40', Heartbeat.notification_id)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # 🔴 **積めたかを返し、処理し終えるまで起点はそれを越えない**（#637）。
    def test_the_checkpoint_waits_for_queued_notifications
      FileUtils.rm_f(Heartbeat.path)
      Heartbeat.record_notification_id('10')
      subject = responder
      subject.define_singleton_method(:handle) {|*| :respond}

      assert_true(subject.idle?)
      assert_true(subject.call(notification.merge('id' => '20')))
      assert_true(subject.call(notification.merge('id' => '11')))
      subject.send(:handle_safely, notification.merge('id' => '20'), Time.now)

      assert_equal('10', Heartbeat.notification_id)
      assert_false(subject.idle?)

      subject.send(:handle_safely, notification.merge('id' => '11'), Time.now)

      assert_equal('20', Heartbeat.notification_id)
      assert_true(subject.idle?)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end
  end
end
