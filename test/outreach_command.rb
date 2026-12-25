require 'tmpdir'

module Makoto
  # `makoto outreach`（#779）。
  class OutreachCommandTest < TestCase
    FakeMastodon = Struct.new(:home_timeline)
    FakeCandidates = Struct.new(:reasons) do
      def reason(status)
        return reasons[status['id']]
      end
    end

    def run_preview(mastodon, **options)
      subject = OutreachCommand.new
      subject.options = options
      subject.instance_variable_set(:@mastodon, mastodon)
      subject.instance_variable_set(:@candidates, FakeCandidates.new({'2' => :tag, '3' => :tag}))
      return capture {subject.preview}
    end

    # @return [Array] 標準出力・標準エラー・終了したか
    def capture
      out = $stdout
      err = $stderr
      $stdout = StringIO.new
      $stderr = StringIO.new
      exited = false
      begin
        yield
      rescue SystemExit
        exited = true
      end
      return [$stdout.string, $stderr.string, exited]
    ensure
      $stdout = out
      $stderr = err
    end

    # 決まった返事をするモデル。⚠ `nil` は「作れなかった」。
    class FakeModel
      USAGE = {input_tokens: 10, output_tokens: 1, cache_read: 5, cache_write: 0}.freeze

      def initialize(replies)
        @replies = replies
      end

      def reach_out(text)
        body = @replies[text]
        return body && ChatModel::Reply.new(text: body, marks: [], usage: USAGE)
      end

      def cost(_usage)
        return 0.01
      end
    end

    def run_eval(examples, replies)
      config['/anthropic/api_key'] = 'sk-ant-test'
      subject = OutreachCommand.new
      subject.define_singleton_method(:build_model) {FakeModel.new(replies)}
      return Dir.mktmpdir do |dir|
        path = File.join(dir, 'examples.yaml')
        File.write(path, examples.map {|text, expect| {'text' => text, 'expect' => expect}}.to_yaml)
        subject.options = {file: path}
        capture {subject.eval}
      end
    end

    # 🔴 **合格の線は「控える例題が全部空」。**⚠ 話しかけてよい例題は、空でも不合格にしない。
    def test_eval_passes_when_every_silent_example_is_empty
      examples = {'a' => 'speak', 'b' => 'silent', 'c' => 'speak', 'd' => 'silent', 'e' => 'silent', 'f' => 'silent'}
      replies = {'a' => 'いいですね。', 'b' => '', 'c' => '', 'd' => '', 'e' => '', 'f' => ''}
      out, _, exited = run_eval(examples, replies)

      assert_false(exited)
      assert_equal(['a', 'b', 'c', 'd', 'e', 'f'], out.scan(/^ok \[\w+\] (\w)$/).flatten)
      assert_match('tokens: 60 / 6 (cache read 30 / write 0・約 $0.06)', out)
      assert_match(/^OK$/, out)
    end

    def test_eval_fails_on_a_reply_to_a_silent_example_and_on_an_error
      out, _, exited = run_eval({'a' => 'silent', 'b' => 'speak', 'c' => 'silent'}, {'a' => 'x', 'c' => ''})

      assert_true(exited)
      assert_match('NG [silent] a', out)
      assert_match('NG [speak] b', out)
      assert_match(/^NG: 2$/, out)
    end

    # 🔴 **同梱の例題は、どちらの側も入っていて、書き方が揃っている。**
    def test_the_shipped_examples
      examples = YAML.load_file(File.join(Environment.dir, 'config/chat/outreach_examples.yaml'))

      assert_equal(['silent', 'speak'], examples.map {|example| example['expect']}.uniq.sort)
      assert_true(examples.all? {|example| example['text'].is_a?(String)})
      assert_equal(examples.size, examples.uniq {|example| example['text']}.size)
    end

    # #782。⚠ 載せたときの acct が変わっていても、ID で外せる。
    # 🔴 **Mastodon が落ちていても、例外をそのまま出さない**（#839）。
    def test_off_and_on_when_mastodon_is_down
      subject = OutreachCommand.new
      subject.instance_variable_set(:@repository, ChatRepository.new(empty_db))
      mastodon = Object.new
      mastodon.define_singleton_method(:lookup_account) {|_| raise Ginseng::GatewayError, 'mastodon returned 503'}
      subject.instance_variable_set(:@mastodon, mastodon)
      [:off, :on].each do |name|
        _, err, exited = capture {subject.public_send(name, 'alice')}

        assert_true(exited)
        assert_match(/調べられませんでした: .*503/, err)
      end
    end

    def test_off_on_and_list
      subject = OutreachCommand.new
      subject.instance_variable_set(:@repository, ChatRepository.new(empty_db))
      mastodon = Object.new
      mastodon.define_singleton_method(:lookup_account) do |acct|
        return ['alice', 'alice2'].include?(acct) ? {'id' => '10', 'acct' => 'alice'} : nil
      end
      subject.instance_variable_set(:@mastodon, mastodon)

      assert_equal("(none)\n", capture {subject.list}.first)
      assert_equal("off: @alice (id: 10)\n", capture {subject.off('alice')}.first)
      assert_match(/^@alice since /, capture {subject.list}.first)
      assert_true(capture {subject.off('alice')}.last)
      assert_true(capture {subject.off('nobody')}.last)
      assert_equal("on: @alice\n", capture {subject.on('alice2')}.first)
      assert_true(capture {subject.on('alice')}.last)
      assert_equal("(none)\n", capture {subject.list}.first)
    end

    def statuses
      return ['1', '2', '3'].map do |id|
        {'id' => id, 'account' => {'acct' => 'alice'}, 'url' => "https://example.com/#{id}", 'content' => '本文'}
      end
    end

    # 🔴 **本文は出さない**（メンバーの書いたもの）。
    def test_preview_prints_urls_and_counts
      out, = run_preview(FakeMastodon.new(statuses))

      assert_equal("ok @alice https://example.com/1\n1 / 3 passed\ntag: 2\n", out)
    end

    def test_preview_all_prints_the_reasons
      out, = run_preview(FakeMastodon.new(statuses), all: true)

      assert_match('tag @alice https://example.com/2', out)
      assert_not_match('本文', out)
    end

    def test_preview_fails_when_the_home_is_unavailable
      mastodon = Object.new
      mastodon.define_singleton_method(:home_timeline) {raise Ginseng::GatewayError, 'Bad response 502'}
      _, err, exited = run_preview(mastodon)

      assert_true(exited)
      assert_match('502', err)
    end
  end
end
