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
      out = $stdout
      err = $stderr
      $stdout = StringIO.new
      $stderr = StringIO.new
      exited = false
      begin
        subject.preview
      rescue SystemExit
        exited = true
      end
      return [$stdout.string, $stderr.string, exited]
    ensure
      $stdout = out
      $stderr = err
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
