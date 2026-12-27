module Makoto
  # 自分から話しかける常駐のスレッド（#783・設計は #739）。
  class OutreachWorkerTest < TestCase
    FakeService = Struct.new(:home_timeline, :posts) do
      def post_status(text, **)
        posts.push({text:, **})
        return {'id' => 'posted'}
      end
    end

    # 呼ばれるたびに、並べた理由を順に返す（最後のものは繰り返す）。
    FakeCandidates = Struct.new(:reasons) do
      def reason(_status)
        return reasons.size > 1 ? reasons.shift : reasons.first
      end
    end

    FakeModel = Struct.new(:reply, :texts) do
      def reach_out(text)
        texts.push(text)
        return reply
      end
    end

    # ⚠ **`setup` メソッドではなくコールバックで開ける**（→ `OutreachGateTest`）。
    setup do
      config['/chat/enabled'] = true
      config['/chat/outreach/enabled'] = true
      config['/chat/outreach/draft'] = false
      config['/anthropic/api_key'] = 'sk-ant-test'
      config['/streaming/enabled'] = true
      config['/chat/owner'] = 'owner'
      @status = {
        'id' => '100',
        'url' => 'https://example.com/@alice/100',
        'account' => {'id' => '10', 'acct' => 'alice@example.com'},
        'content' => '<p>夕焼けがきれいだった</p>',
      }
      @service = FakeService.new([@status], [])
      @repository = ChatRepository.new(empty_db)
      @gate = OutreachGate.new(repository: @repository)
      @candidates = FakeCandidates.new([nil])
      @model = FakeModel.new(reply('いい夕焼けでしたね。@bob さんにも。'), [])
    end

    def reply(text)
      return ChatModel::Reply.new(text:, marks: [], usage: {})
    end

    def worker(ready: -> {true}, **)
      subject = OutreachWorker.new(service: @service, gate: @gate, candidates: @candidates, model: @model, **)
      subject.ready = ready
      return subject
    end

    def counts
      return [:outreach_try, :outreach].map {|kind| @repository.count(kind, Time.now - 60, account_id: '10')}
    end

    # 🔴 **`unlisted` で、相手にだけ宛てて返す。**⚠ 本文の `@` はメンションにしない。
    def test_it_posts_an_unlisted_reply
      assert_equal(:posted, worker.patrol)
      assert_equal([{
        text: '@alice@example.com いい夕焼けでしたね。＠bob さんにも。',
        visibility: 'unlisted',
        in_reply_to_id: '100',
        idempotency_key: 'makoto-outreach-100',
      }], @service.posts)
      assert_equal(['夕焼けがきれいだった'], @model.texts)
      assert_equal([1, 1], counts)
    end

    # 🔴 **試行は LLM を呼ぶ前に数える**（落ちても費用はかかる）。
    def test_a_try_is_counted_before_the_model
      seen = nil
      counter = -> {counts}
      @model.define_singleton_method(:reach_out) do |_text|
        seen = counter.call
        nil
      end

      assert_equal(:failed, worker.patrol)
      assert_equal([1, 0], seen)
    end

    # 🔴 **落ち始めの 1 回だけ Sentry へ送り、続いていることは `makoto status` が言う**（v1.6.0 のリリース前レビュー）。
    def test_repeated_failures_are_reported_once_and_shown
      Heartbeat.clear_outreach_failures
      subject = worker
      reports = []
      subject.define_singleton_method(:report_error) {|error, **_| reports.push(error)}
      timeline = @service.home_timeline
      @service.define_singleton_method(:home_timeline) {raise Ginseng::AuthError, 'mastodon returned 403'}

      2.times {assert_equal(:error, subject.patrol)}

      assert_empty(Health.new.send(:outreach_warnings))
      subject.patrol

      assert_equal(1, reports.size)
      assert_match(/outreach patrol failed 3 times in a row/, Health.new.send(:outreach_warnings).first)
      config['/chat/outreach/enabled'] = false

      assert_empty(Health.new.send(:outreach_warnings))
      config['/chat/outreach/enabled'] = true
      @service.define_singleton_method(:home_timeline) {timeline}
      subject.patrol

      assert_equal(0, Heartbeat.outreach_failures)
    ensure
      Heartbeat.clear_outreach_failures
    end

    # 🔴 **ホームを読めた後で落ち続けても、数え続ける**（PR #840 の Codex の P2）。
    def test_failures_after_the_timeline_are_counted
      Heartbeat.clear_outreach_failures
      subject = worker
      reports = []
      subject.define_singleton_method(:report_error) {|error, **_| reports.push(error)}
      @gate.define_singleton_method(:pick) {|_| raise Sequel::DatabaseError, 'locked'}
      3.times {subject.patrol}

      assert_equal([3, 1], [Heartbeat.outreach_failures, reports.size])
    ensure
      Heartbeat.clear_outreach_failures
    end

    # 🔴 **下書きの DM が、細工した URL で第三者に届かない**（v1.6.0 のリリース前レビュー）。
    def test_a_crafted_url_does_not_mention_anyone
      config['/chat/outreach/draft'] = true
      @status['url'] = 'https://evil.example/?x @victim@example.org'

      assert_equal(:drafted, worker.patrol)
      assert_not_match(/victim/, @service.posts.first[:text])
      assert_equal('https://a.example/@alice/1', ChatThread.safe_url({'url' => 'https://a.example/@alice/1'}))
      assert_equal('https://a.example/?x,%40v%40b.example', ChatThread.safe_url({'url' => 'https://a.example/?x,@v@b.example'}))
    end

    # 🔴 **日付を騙している間は起こさない。**
    def test_time_travel_closes_it
      assert_true(OutreachWorker.enabled?)
      TimeTravel.define_singleton_method(:active?) {true}

      assert_false(OutreachWorker.enabled?)
    ensure
      TimeTravel.define_singleton_method(:active?) {@active.present?}
    end

    # ⚠ 間隔の設定が壊れていても回り続ける。
    def test_a_bad_interval_falls_back
      config['/chat/outreach/interval'] = 'ten'

      assert_equal(600, worker.send(:interval))
    end

    # 🔴 **1 日 1 回まで**（次の回は門が閉じ、LLM も呼ばない）。
    def test_the_next_patrol_is_closed
      subject = worker
      subject.patrol

      assert_equal(:closed, subject.patrol)
      assert_equal(1, @model.texts.size)
      assert_equal(1, @service.posts.size)
    end

    # 🔴 **下書きモードはオーナーへの DM だけ。**🔴🔴 **相手をメンションしない**（DM はメンションした全員に届く）。
    def test_draft_mode_only_tells_the_owner
      config['/chat/outreach/draft'] = true

      assert_equal(:drafted, worker.patrol)
      assert_equal(1, @service.posts.size)
      post = @service.posts.first

      assert_equal('direct', post[:visibility])
      assert_nil(post[:in_reply_to_id])
      # ⚠ Mastodon は、`/` や文字のすぐ後ろの `@` をメンションにしない（URL の `/@alice`・`alice@example.com`）。
      assert_equal(['@owner'], post[:text].scan(%r{(?<![/[:word:]])@[[:word:]]+}))
      assert_include(post[:text], 'https://example.com/@alice/100')
      assert_include(post[:text], 'いい夕焼けでしたね。')
      assert_equal([1, 1], counts)
    end

    # ⚠ **空の返事 ＝ 話しかけない**（試行には数え、投稿には数えない）。作れなかったときも同じ。
    def test_silence_and_failure_count_as_a_try_only
      @model.reply = reply('')

      assert_equal(:silent, worker.patrol)
      assert_equal([1, 0], counts)
      @status['id'] = '101'
      @status['account'] = {'id' => '11', 'acct' => 'bob'}
      @model.reply = nil

      assert_equal(:failed, worker.patrol)
      assert_empty(@service.posts)
    end

    # 🔴 **LLM を待つ間に話しかけてはいけなくなったら、やめる**（実況の窓に入った・「話しかけないで」と言われた）。
    def test_it_checks_again_before_posting
      [:commentary, :stopped].each_with_index do |reason, index|
        @status['id'] = index.to_s
        @status['account'] = {'id' => (20 + index).to_s, 'acct' => 'bob'}
        @candidates.reasons = [nil, reason]

        assert_equal(:dropped, worker.patrol)
      end

      assert_empty(@service.posts)
      assert_equal(0, @repository.count(:outreach, Time.now - 60))
    end

    # 🔴 **届いたメンションを処理し終えるまで話しかけない**（#839 — その中に「話しかけないで」がありうる）。
    def test_it_waits_until_mentions_are_handled
      assert_equal(:closed, worker(ready: -> {false}).patrol)
      assert_empty(@model.texts)
      answers = [true, false]

      assert_equal(:dropped, worker(ready: -> {answers.shift}).patrol)
      assert_empty(@service.posts)
    end

    # 🔴 **確かめ方を渡し忘れたら、話しかけない側に倒れる。**
    def test_it_is_closed_without_a_ready_check
      subject = OutreachWorker.new(service: @service, gate: @gate, candidates: @candidates, model: @model)

      assert_equal(:closed, subject.patrol)
    end

    def test_nothing_passed_does_not_call_the_model
      @candidates.reasons = [:tag]

      assert_equal(:none, worker.patrol)
      assert_empty(@model.texts)
      assert_equal([0, 0], counts)
    end

    # 🔴 **投稿に失敗しても、数えたまま**（届いたかが分からないので、続けて話しかけない）。
    def test_a_failed_post_is_still_counted
      @service.define_singleton_method(:post_status) {|*, **| raise Ginseng::GatewayError, 'mastodon returned 502'}

      assert_equal(:error, worker.patrol)
      assert_equal([1, 1], counts)
    end

    # 🔴 **1 回落ちても、次の回へ続く**（スレッドを死なせない・返事と定時の投稿も止めない）。
    def test_the_loop_survives_errors
      calls = 0
      @service.define_singleton_method(:home_timeline) do
        calls += 1
        raise Ginseng::GatewayError, 'mastodon returned 503'
      end
      waits = []
      subject = nil
      sleeper = lambda do |seconds|
        waits.push([seconds, calls])
        subject.stop if waits.size == 3
      end
      subject = worker(sleeper:)
      subject.run

      # 🔴 **1 回目の前にも間隔を置く**（#839 — 起動直後は、たまったメンションの「話しかけないで」を先に処理する）。
      assert_equal([[600, 0], [600, 1], [600, 2]], waits)
      assert_equal(2, calls)
    end

    # 🔴 **値を空にしても、常駐が落ちず、話しかけない側・下書きの側に倒れる**（#839）。
    def test_blank_values_are_safe
      config['/chat/outreach/draft'] = nil

      assert_equal(:draft, OutreachWorker.mode)
      config['/chat/outreach/interval'] = nil

      assert_equal(600, worker.send(:interval))
      ['/chat/outreach/enabled', '/chat/enabled', '/streaming/enabled'].each do |key|
        config[key] = nil

        assert_equal(:off, OutreachWorker.mode, key)
        config[key] = true
      end
    end

    # 🔴 **開けたつもりなのに閉じている理由を言う**（#839）。
    def test_state
      assert_equal('on', OutreachWorker.state)
      {'/chat/enabled' => 'chat', '/streaming/enabled' => 'streaming'}.each do |key, name|
        config[key] = false

        assert_equal("off (#{name} is disabled)", OutreachWorker.state)
        config[key] = true
      end
      config['/anthropic/api_key'] = ''

      assert_equal('off (no API key)', OutreachWorker.state)
      config['/chat/outreach/enabled'] = false

      assert_equal('off', OutreachWorker.state)
    end

    # 🔴 **閉じているときはスレッドを起こさない。**
    def test_it_does_not_start_when_closed
      ['/chat/outreach/enabled', '/chat/enabled', '/streaming/enabled'].each do |key|
        config[key] = false

        assert_equal(:off, OutreachWorker.mode, key)
        assert_nil(worker.start, key)
        config[key] = true
      end
      config['/anthropic/api_key'] = ''

      assert_nil(worker.start)
    end

    def test_it_starts_and_stops
      subject = worker(sleeper: ->(_) {sleep})
      thread = subject.start

      subject.stop

      assert_false(thread.alive?)
    end

    # 🔴 **開けても、まず下書き。**
    def test_the_shipped_default_is_draft
      outreach = YAML.load_file(File.join(Environment.dir, 'config/application.yaml')).dig('chat', 'outreach')

      assert_equal([false, true, '10m'], outreach.values_at('enabled', 'draft', 'interval'))
      config['/chat/outreach/draft'] = 'false'

      assert_equal(:draft, OutreachWorker.mode)
      config['/chat/outreach/draft'] = false

      assert_equal(:on, OutreachWorker.mode)
    end
  end
end
