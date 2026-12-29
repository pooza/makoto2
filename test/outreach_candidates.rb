module Makoto
  # 自分から話しかける候補の絞り込み（#779・設計は #739）。
  class OutreachCandidatesTest < TestCase
    # 木曜 15:00（実況の窓の外）。
    NOW = Time.new(2026, 12, 24, 15, 0, 0, '+09:00')

    def setup
      super
      @followers = ['10', '11']
      @stopped = []
      config['/chat/outreach/candidate/ignore_tags'] = ['Default']
      config['/chat/outreach/candidate/block_tags'] = ['実況', 'OnAir']
      @subject = subject
    end

    def subject(now: NOW, followed_by: nil)
      return OutreachCandidates.new(
        own_id: '1',
        followed_by: followed_by || ->(id) {@followers.include?(id)},
        stopped: ->(id) {@stopped.include?(id)},
        clock: -> {now},
      )
    end

    def status(now: NOW, account: {}, **overrides)
      return {
        'id' => '100',
        'account' => {'id' => '10', 'acct' => 'alice', 'bot' => false}.merge(account),
        'visibility' => 'public',
        'created_at' => (now - 60).iso8601,
        'content' => '<p>今日はいい天気だから散歩に行こうと思う</p>',
        'spoiler_text' => '',
        'sensitive' => false,
        'media_attachments' => [],
        'mentions' => [],
        'tags' => [],
      }.merge(overrides.transform_keys(&:to_s))
    end

    def test_a_plain_public_post_by_a_follower_passes
      assert_nil(@subject.reason(status))
      passed = @subject.select([status, status(id: '101', visibility: 'unlisted')])

      assert_equal(['100'], passed.map {|entry| entry['id']})
    end

    # 🔴 **フォロワーだけ・サーバーは問わない**（2026-12-20・オーナー）。
    def test_followers_on_any_server
      remote = {'acct' => 'bob@example.com'}

      assert_nil(@subject.reason(status(account: remote)))
      assert_equal(:not_follower, @subject.reason(status(account: remote.merge('id' => '99'))))
      assert_equal(:own, @subject.reason(status(account: {'id' => '1'})))
      assert_equal(:bot, @subject.reason(status(account: {'bot' => true})))
    end

    # 🔴 **一覧が引けなければ落とす**（「フォロワーでない」とも「話しかけてよい」とも答えない）。
    def test_unknown_followers_are_dropped
      failing = subject(followed_by: ->(_) {raise Ginseng::GatewayError, 'not loaded yet'})

      assert_equal(:followers_unknown, failing.reason(status))
    end

    def test_stopped_accounts_are_dropped
      @stopped.push('10')

      assert_equal(:stopped, @subject.reason(status))
    end

    # 🔴 **既定の判定は、ブロック・ペナルティ・「話しかけないで」（#782）・返事の上限を見る。**
    def test_the_default_stop
      account = {'id' => '10', 'acct' => 'alice'}
      {
        block: ->(repository) {repository.block('10', 'alice', note: nil)},
        penalty: ->(repository) {ChatGate.new(repository:).mark(account, reason: 'x', now: NOW - 60)},
        opt_out: ->(repository) {repository.opt_out('10', 'alice')},
        quota: ->(repository) {repository.record('10', 'alice', :respond, NOW - 60)},
      }.each do |name, stop|
        config['/chat/limit/account/hour'] = 1
        repository = ChatRepository.new(Database.migrate(Database.connect('sqlite:/')))
        subject = OutreachCandidates.new(own_id: '1', followed_by: ->(_) {true}, clock: -> {NOW})
        subject.instance_variable_set(:@repository, repository)

        assert_nil(subject.reason(status), name)
        stop.call(repository)

        assert_equal(:stopped, subject.reason(status), name)
      end
    end

    # 🔴 **`public` だけ** — フォロワー限定はホームに来ても、中身を別の集合へ出さない。
    def test_only_public_posts
      ['unlisted', 'private', 'direct', nil].each do |visibility|
        assert_equal(:not_public, @subject.reason(status(visibility:)))
      end
    end

    def test_posts_with_extras_are_dropped
      {
        reblog: [{reblog: {'id' => '5'}}],
        reply: [{in_reply_to_id: '5'}, {in_reply_to_account_id: '10'}],
        spoiler: [{spoiler_text: 'ネタバレ'}],
        sensitive: [{sensitive: true}],
        media: [{media_attachments: [{'id' => '1'}]}],
        poll: [{poll: {'id' => '1'}}],
        quote: [{quote: {'state' => 'accepted'}}],
        mention: [{mentions: [{'id' => '11'}]}],
        url: [
          {card: {'url' => 'https://example.com'}},
          {content: '<p>見てこれ https://example.com/a すごい</p>'},
          {content: '<p>このニュースを見て <a href="https://example.com/news">記事はこちら</a></p>'},
        ],
      }.each do |reason, cases|
        cases.each {|fields| assert_equal(reason, @subject.reason(status(**fields)), fields.inspect)}
      end
    end

    def tagged(text, *names, inline: false)
      links = names.map do |name|
        %(<a href="https://example.com/tags/#{name}" class="mention hashtag" rel="tag">#<span>#{name}</span></a>)
      end
      content = "<p>#{text}#{inline ? ' ' : '</p><p>'}#{links.join(' ')}</p>"
      return status(content:, tags: names.map {|name| {'name' => name.downcase}})
    end

    # 🔴 **最後の行にまとまったタグは数えない**（モロヘイヤが足す・#784）。⚠ 数えると、作品や歌の話ほど落ちる。
    # ⚠ 字数にも入れない（短い投稿が下限を越える）。
    def test_tags_on_the_last_line_are_ignored
      assert_nil(@subject.reason(tagged('今日は散歩に行こうと思う', 'Default')))
      assert_nil(@subject.reason(tagged('今日は歌をたくさん聴いた', 'ドキドキ_プリキュア', '宮本佳那子', 'default')))
      assert_equal(:short, @subject.reason(tagged('ねむい', 'ドキドキ_プリキュア', 'default')))
      assert_equal(:short, @subject.reason(status(content: '<p>#ドキドキ_プリキュア #default</p>')))
    end

    # 🔴 **実況のタグは、最後の行に付いていても落とす。**
    def test_block_tags_are_dropped_anywhere
      assert_equal(:tag, @subject.reason(tagged('今日は散歩に行こうと思う', 'プリキュア', '実況', 'default')))
      assert_equal(:tag, @subject.reason(tagged('今日は散歩に行こうと思う', 'onair')))
    end

    # 🔴 **実況の語を含むタグも落とす**（`#実況中` など・v1.6.0 のリリース前レビュー）。
    def test_block_tags_match_a_part
      assert_equal(:tag, @subject.reason(tagged('今日は散歩に行こうと思う', '実況中', 'default')))
      assert_equal(:tag, @subject.reason(tagged('今日は散歩に行こうと思う', 'プリキュア実況')))
    end

    # 🔴 **Misskey のタグには class が無い**（v1.6.0 のリリース前レビュー）。⚠ ふつうのリンクは落とす。
    def test_misskey_tags_are_not_links
      # ⚠ Misskey が付ける `rel="tag"` は、受けた Mastodon が書き換えるので手がかりにならない。
      tag = '<a href="https://mk.example/tags/a" rel="nofollow noopener" target="_blank">#プリキュア</a>'
      link = '<a href="https://example.com/a">記事</a>'

      tags = [{'name' => 'プリキュア'}]

      assert_nil(@subject.reason(status(content: "<p>今日は歌をたくさん聴いた<br>#{tag}</p>", tags:)))
      assert_equal(:url, @subject.reason(status(content: "<p>今日は歌をたくさん聴いた#{link}<br>#{tag}</p>", tags:)))
    end

    # 🔴 **タグに見えるだけの、記事へのリンクは落とす**（#852）。⚠ 全角・大文字のタグは、そろえて比べる。
    def test_links_that_look_like_tags_are_dropped
      body = '<p>今日は歌をたくさん聴いた</p>'
      link = ->(text) {%(<p><a href="https://example.com/news">#{text}</a></p>)}
      tags = [{'name' => 'precure'}]

      assert_equal(:url, @subject.reason(status(content: body + link.call('#ニュース'))))
      assert_equal(:url, @subject.reason(status(content: body + link.call('#ニュース'), tags:)))
      assert_nil(@subject.reason(status(content: body + link.call('#Precure'), tags:)))
      assert_nil(@subject.reason(status(content: body + link.call('＃ＰＲＥＣＵＲＥ'), tags:)))
    end

    # ⚠ タグを並べて長さの上限をすり抜けない。⚠ 中黒もタグの文字。
    def test_long_tag_lines_are_dropped
      many = (1..200).map {|i| "タグの長い名前その#{i}"}

      assert_equal(:long, @subject.reason(tagged('今日は歌をたくさん聴いた', *many)))
      assert_nil(@subject.reason(tagged('今日は歌をたくさん聴いた', 'スター・トゥインクル')))
    end

    # 🔴 **会話を打ち切ったことのある相手には、こちらから話しかけない。**
    def test_closed_accounts_are_stopped
      repository = ChatRepository.new(empty_db)
      subject = OutreachCandidates.new(own_id: '1', followed_by: ->(_) {true})
      subject.instance_variable_set(:@repository, repository)

      assert_false(subject.send(:default_stopped?, '10'))
      repository.close_thread('5', '10', 'backstage')

      assert_true(subject.send(:default_stopped?, '10'))
    end

    # 🔴 **本人が本文の中に書いたタグは落とす。**⚠ 既定のタグだけは、本文と同じ行にあっても数えない。
    def test_tags_in_the_body_are_dropped
      assert_equal(:tag, @subject.reason(tagged('今日は散歩に行こうと思う', '企画', inline: true)))
      assert_nil(@subject.reason(tagged('今日は散歩に行こうと思う', 'Default', inline: true)))
      mixed = '<p>今日は #企画 の一日目なので散歩に行く</p><p>#企画 #default</p>'

      assert_equal(:tag, @subject.reason(status(content: mixed)))
      assert_nil(@subject.reason(status(content: '<p>C#の本と、くじの #1 を持って帰ってきた</p>')))
    end

    def test_length_and_age
      assert_equal(:short, @subject.reason(status(content: '<p>ねむい</p>')))
      assert_equal(:long, @subject.reason(status(content: "<p>#{'あ' * 301}</p>")))
      assert_nil(@subject.reason(status(created_at: (NOW - (15 * 60)).iso8601)))
      assert_equal(:stale, @subject.reason(status(created_at: (NOW - (16 * 60)).iso8601)))
      assert_equal(:stale, @subject.reason(status(created_at: 'not a time')))
      assert_equal(:stale, @subject.reason(status(created_at: nil)))
    end

    # 🔴 **実況の窓では、強い窓も弱い窓も話しかけない。**書かれた時刻と、いまの両方を見る。
    def test_commentary_windows
      sunday = Time.new(2026, 12, 27, 8, 40, 0, '+09:00')
      night = Time.new(2026, 12, 24, 20, 10, 0, '+09:00')

      [sunday, night].each do |now|
        assert_equal(:commentary, subject(now:).reason(status(now:)))
      end
      after = Time.new(2026, 12, 24, 20, 35, 0, '+09:00')

      assert_equal(:commentary, subject(now: after).reason(status(created_at: (after - 600).iso8601)))
      assert_nil(subject(now: after).reason(status(now: after)))
      before = Time.new(2026, 12, 24, 20, 1, 0, '+09:00')

      assert_equal(:commentary, subject(now: before).reason(status(created_at: (before - 300).iso8601)))
    end

    # ⚠ **安い判定から先に見る** — 中身で落ちる投稿のために一覧を引かない。
    def test_content_is_checked_before_the_roster
      calls = 0
      counting = subject(followed_by: ->(_) {(calls += 1) && true})
      counting.reason(status(visibility: 'private'))

      assert_equal(0, calls)
    end

    def test_a_bad_max_age_is_a_config_error
      config['/chat/outreach/candidate/max_age'] = 'x'

      assert_raise(Ginseng::ConfigError) {@subject.reason(status)}
    end
  end
end
