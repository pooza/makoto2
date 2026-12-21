module Makoto
  class ChatToolsTest < TestCase
    GIRLS = [
      {girl_name: 'cure_black', precure_name: 'キュアブラック', human_name: '美墨 なぎさ', cast_name: '本名 陽子'},
      {girl_name: 'cure_sky', precure_name: 'キュアスカイ', human_name: 'ソラ・ハレワタール', cast_name: '関根 明良'},
      # ⚠ cure-api の `title` は作品名ではなく称号（v1.2.0 のリリース前レビューの赤）。
      {
        girl_name: 'cure_rosetta', precure_name: 'キュアロゼッタ', human_name: '四葉 ありす', cast_name: '渕上 舞',
        title: 'ひだまりポカポカ'
      },
    ].freeze

    def setup
      super
      @tools = ChatTools.new(tracks: TrackRepository.new(track_db), impressions: Impressions.new('/nonexistent/impressions.yaml'))
      stub_singers
      stub_themes([])
    end

    def girls_url
      return "#{config['/cure_api/url']}/girls"
    end

    def stub_girls(body = GIRLS.to_json)
      return stub_request(:get, girls_url).to_return(status: 200, body: body,
        headers: {'Content-Type' => 'application/json'})
    end

    SINGERS = [
      {name: '池田 彩', members: [], nicknames: ['あやさん']},
      {name: '工藤 真由', members: [], nicknames: ['くどまゆ', 'くどうしゃん', 'まゆちゃん']},
      {name: '五條 真由美', members: [], nicknames: ['まいこ', 'まゆちゃん']},
    ].freeze

    def singers_url
      return "#{config['/cure_api/url']}/singers"
    end

    def stub_singers(body = SINGERS.to_json)
      return stub_request(:get, singers_url).to_return(status: 200, body: body,
        headers: {'Content-Type' => 'application/json'})
    end

    SERIES = [
      {key: 'dokidoki', title: 'ドキドキ！プリキュア'},
      {key: 'fresh', title: 'フレッシュプリキュア！'},
      {key: 'hugtto', title: 'HUGっと！プリキュア'},
    ].freeze

    THEMES = [
      {series: 'dokidoki', role: 'ED', period: '第27話 - 第49話', title: 'ラブリンク', singer: '吉田仁美'},
      {series: 'fresh', role: 'ED', period: '', title: 'H@ppy Together!!!', singer: '林桃子'},
      {series: 'hugtto', role: '挿入歌', period: '第36話', title: 'H@ppy Together!!!', singer: '林桃子'},
      {series: 'fresh', role: 'OP', period: '前期', title: 'レッツ！', singer: '茂家瑞季'},
      {series: 'fresh', role: 'OP', period: '後期', title: 'レッツ！ 〜Hybrid ver.〜', singer: '茂家瑞季'},
      {series: 'dokidoki', role: 'OP', period: '別の作品', title: 'レッツ！ (Ver.Max Heart)', singer: '茂家瑞季'},
      {series: 'hugtto', role: '挿入歌', period: '第39話', title: 'ハロウィン!（インストゥルメンタル）', singer: '北川理恵'},
    ].freeze

    def cure_list(path)
      return "#{config['/cure_api/url']}/#{path}"
    end

    def stub_themes(themes = THEMES)
      stub_request(:get, cure_list('series')).to_return(status: 200, body: SERIES.to_json,
        headers: {'Content-Type' => 'application/json'})
      return stub_request(:get, cure_list('themes')).to_return(status: 200, body: themes.to_json,
        headers: {'Content-Type' => 'application/json'})
    end

    # 曲名 => `search_songs` が添えた役割（無ければ nil）。
    def themes_for(name)
      track_db[:track].where(id: 3000).delete
      add_track(3000, name, '歌手', '2020-01-01')
      found = rows(@tools.call('search_songs', {'query' => name})).find {|row| row['title'] == name}
      return found['themes']
    end

    def add_track(id, name, artist, released)
      track_db[:track].insert(id: id, name: name, artist_name: artist, kind: 'vocal',
        release_date: Date.parse(released), dedupe_key: TrackImporter.dedupe_key(name))
    end

    # ⚠ 調べきれなかったことがあると `{songs, notes}` の形になる（#802）。
    def rows(result)
      content = JSON.parse(result.content)
      return content.is_a?(Hash) ? content['songs'] : content
    end

    def notes(result)
      content = JSON.parse(result.content)
      return content.is_a?(Hash) ? content['notes'] : []
    end

    # 🔴 **歌の曲だけを、新しい順に、同じ曲を 1 つにして返す**（劇伴・カラオケは「お勧めの曲」にならない）。
    def test_search_songs_returns_songs_newest_first
      result = @tools.call('search_songs', {'query' => ''})

      assert_false(result.error?)
      titles = rows(result).map {|row| row['title']}

      assert_equal('テストのうた　Ｍｙ　Ｔｒｕｅ　Ｌｏｖｅ！', titles.first)
      assert_equal(1, titles.count('しまうまグルグル'))
      assert_equal('2019-11-02', rows(result).first['released'])
      assert_equal(result.count, titles.size)
    end

    def test_search_songs_narrows_by_query
      titles = rows(@tools.call('search_songs', {'query' => 'しまうま'})).map {|row| row['title']}

      assert_equal(['しまうまグルグル'], titles)
    end

    # 🔴 **濁点が別の文字に分かれた曲名・空白や全角の違う曲名にも当たる**（#757）。
    def test_search_songs_matches_normalized_titles
      add_track(2001, 'HUGっと! 未来☆ドリーマー'.unicode_normalize(:nfd), '宮本 佳那子', '2018-08-08')

      ['ドリーマー', 'ＨＵＧっと！未来☆ドリーマー'].each do |query|
        assert_equal(['宮本 佳那子'], rows(@tools.call('search_songs', {'query' => query})).map {|row| row['artist']}, query)
      end
    end

    # 🔴 **あだ名は本名に読み替えて、名義で引く**（#669・名義の空白の有無は問わない）。
    def test_search_songs_reads_a_nickname_as_the_singer
      stub_singers
      add_track(2001, 'HEART GOES ON', '池田 彩 & 工藤真由', '2011-01-26')
      add_track(2002, 'くどまゆのうた', 'だれか', '2011-01-27')
      titles = rows(@tools.call('search_songs', {'query' => 'くどまゆ'})).map {|row| row['title']}

      assert_equal(['HEART GOES ON'], titles)
    end

    # 🔴 **2 人以上に当たるあだ名・辞書に無い語は、語のまま引く**（推測で本名に結びつけない）。
    def test_search_songs_keeps_ambiguous_or_unknown_words
      stub_singers
      add_track(2001, 'HEART GOES ON', '池田 彩 & 工藤真由', '2011-01-26')
      add_track(2002, 'まゆちゃんのうた', 'だれか', '2011-01-27')

      assert_equal(['まゆちゃんのうた'], rows(@tools.call('search_songs', {'query' => 'まゆちゃん'})).map {|row| row['title']})
      assert_equal(['しまうまグルグル'], rows(@tools.call('search_songs', {'query' => 'しまうま'})).map {|row| row['title']})
    end

    # ⚠ `/singers` が引けなくても、道具は止めない（語のまま引く）。
    def test_search_songs_survives_without_singers
      stub_request(:get, singers_url).to_return(status: 503)

      assert_false(@tools.call('search_songs', {'query' => 'しまうま'}).error?)
    end

    # 🔴 **役割のある曲にだけ `themes` を添える**（#757）。⚠ 空の話数は渡さない。複数あれば全部並べる。
    def test_search_songs_adds_the_roles_of_a_song
      stub_themes

      assert_equal(
        [{'series' => 'ドキドキ！プリキュア', 'role' => 'ED', 'period' => '第27話 - 第49話', 'singer' => '吉田仁美'}],
        themes_for('ラブリンク'),
      )
      assert_equal([['フレッシュプリキュア！', 'ED', nil], ['HUGっと！プリキュア', '挿入歌', '第36話']],
        themes_for('H@ppy Together!!!').map {|theme| theme.values_at('series', 'role', 'period')})
      assert_nil(themes_for('左胸Jewel'))
    end

    # 🔴 **版まで同じものを先に見て、無ければ版の但し書きを落として当てる**（前期と後期を取り違えない）。
    def test_search_songs_matches_the_version_first
      stub_themes

      {
        'レッツ!' => '前期',
        'レッツ!(TVサイズ)' => '前期',
        'レッツ!~Hybrid ver.~' => '後期',
        'レッツ!~Hybrid ver.~ (『フレッシュ』より)' => '後期',
        'レッツ!(Ver.Max Heart)(映画サイズ)' => '別の作品',
      }.each do |name, period|
        assert_equal([period], themes_for(name)&.map {|theme| theme['period']}, name)
      end
    end

    # 🔴 **供給元と表記が違うだけの曲にも付ける**（#788）。⚠ 括弧の後ろに続く但し書きと、別の文字の菱形。
    def test_search_songs_matches_other_notations
      stub_themes(THEMES + [
        {series: 'hugtto', role: 'OP', period: '前半', title: 'Dokkin♢ソング！', singer: '北川理恵'},
        {series: 'hugtto', role: 'OP', period: '後半', title: 'Dokkin♢ソング！Part2', singer: '北川理恵'},
      ])

      {
        'レッツ!(TVサイズ)Type.Ⅰ' => '前期',
        'レッツ!(TVサイズ) Type.IV' => '前期',
        'レッツ! for the Movie(映画size)' => '前期',
        'レッツ!~Hybrid ver.~ for the Movie' => '後期',
        'Dokkin◇ソング!' => '前半',
        'Dokkin◇ソング! Part2(TVサイズ)' => '後半',
      }.each do |name, period|
        assert_equal([period], themes_for(name)&.map {|theme| theme['period']}, name)
      end
      assert_nil(themes_for('レッツ!Prototype.I'))
    end

    # 🔴 **盤によって表記が違う主題歌にも付ける**（#788）。⚠ 「夢見る」の付く別の曲には付けない。
    def test_search_songs_matches_known_spellings
      stub_themes([
        {series: 'fresh', role: 'ED', period: 'A', title: 'ガンバランスdeダンス〜夢みる奇跡たち〜', singer: '宮本佳那子'},
        {series: 'fresh', role: 'ED', period: 'B', title: 'ワンダー☆ウィンター☆ヤッター！！', singer: '五條真由美'},
        {series: 'fresh', role: 'ED', period: 'C', title: 'ムリムリ？！ ありあり！！ INじゃぁな〜い？！', singer: '五條真由美'},
      ])

      {
        'ガンバランス de ダンス～夢みる奇跡たち～' => 'A',
        'ガンバランスdeダンス~夢見る奇跡たち~ (『Yes!プリキュア5』より)' => 'A',
        'ワンダー☆ウインター☆ヤッター!!' => 'B',
        'ムリムリ!? ありあり!! INじゃあな~い?! (TV size)' => 'C',
      }.each do |name, period|
        assert_equal([period], themes_for(name)&.map {|theme| theme['period']}, name)
      end
      assert_nil(themes_for('夢見る奇跡'))
    end

    # 🔴 **同じ題の別の曲には、役割を付けない**（宮本佳那子さんの「ここにいるよ」）。⚠ 元の曲には付ける。
    def test_search_songs_tells_namesakes_apart
      stub_themes([{series: 'dokidoki', role: '挿入歌', period: '第8話', title: 'ここにいるよ', singer: '別の歌手'}])
      index = @tools.send(:themes_index)

      assert_empty(@tools.send(:themes_of, {name: 'ここにいるよ', artist_name: '宮本 佳那子'}, index))
      assert_equal(1, @tools.send(:themes_of, {name: 'ここにいるよ', artist_name: '別の歌手'}, index).size)
    end

    # 🔴 **形の崩れた行だけを飛ばし、残りの役割は付ける**。⚠ Sentry へ送るのは 1 回だけ。
    def test_search_songs_skips_broken_theme_rows
      reported = []
      @tools.define_singleton_method(:report_error) {|error, **_| reported.push(error.message)}
      stub_themes(THEMES + [{series: 'dokidoki', role: 'ED', title: 1}])

      2.times {assert_not_nil(themes_for('ラブリンク'))}
      assert_equal(['themes: 1 broken rows'], reported)
    end

    # ⚠ 劇中で歌の無い演奏だけが流れた曲は、役割にそう書く。
    def test_search_songs_marks_an_instrumental_role
      stub_themes

      assert_equal(['挿入歌（インストゥルメンタル）'], themes_for('ハロウィン!').map {|theme| theme['role']})
    end

    # ⚠ `/themes` が引けなくても、道具は止めない（役割を付けずに返す）。
    def test_search_songs_survives_without_themes
      reported = []
      @tools.define_singleton_method(:report_error) {|error, **_| reported.push(error)}
      stub_request(:get, cure_list('themes')).to_return(status: 503)
      result = @tools.call('search_songs', {'query' => 'しまうま'})

      assert_false(result.error?)
      assert_equal([nil], rows(result).map {|row| row['themes']})
      assert_equal(1, reported.size)
    end

    # 🔴 **調べきれなかったことがモデルに伝わる**（#802）。⚠ 正常なときの形は変えない。
    def test_search_songs_tells_what_it_could_not_look_up
      stub_themes

      # 🔴 `rows` / `notes` はどちらの形も読むので、正常なときの形は生で見る。
      assert_kind_of(Array, JSON.parse(@tools.call('search_songs', {'query' => 'しまうま'}).content))
      @tools.instance_variable_get(:@lists).clear
      stub_request(:get, cure_list('themes')).to_return(status: 503)
      @tools.define_singleton_method(:report_error) {|error, **_| error}

      result = @tools.call('search_songs', {'query' => 'しまうま'})

      assert_equal([ChatTools::THEMES_NOTE], notes(result))
      assert_equal(rows(result).size, result.count)
    end

    # 🔴 **あだ名を読み替えられずに 0 件になっても、「曲が無い」と区別が付く**（#802）。
    def test_search_songs_tells_the_nicknames_are_unavailable
      reported = []
      @tools.define_singleton_method(:report_error) {|_error, **options| reported.push(options[:list])}
      stub_request(:get, singers_url).to_return(status: 503)
      result = @tools.call('search_songs', {'query' => 'くどまゆ'})

      assert_empty(rows(result))
      assert_equal(['singers'], reported)
      assert_include(notes(result), ChatTools::NICKNAME_NOTE)
    end

    # 🔴 **`/series` だけが引けなくても、役割は返す**（作品は鍵のまま・#802）。
    def test_search_songs_keeps_the_roles_without_series
      reported = []
      @tools.define_singleton_method(:report_error) {|_error, **options| reported.push(options[:list])}
      stub_themes
      stub_request(:get, cure_list('series')).to_return(status: 503)
      add_track(3000, 'ラブリンク', '歌手', '2020-01-01')
      result = @tools.call('search_songs', {'query' => 'ラブリンク'})
      theme = rows(result).find {|row| row['title'] == 'ラブリンク'}['themes'].first

      assert_equal(['dokidoki', 'ED'], theme.values_at('series', 'role'))
      assert_equal([ChatTools::SERIES_NOTE], notes(result))
      assert_equal(['series'], reported)
    end

    # 🔴 **cure-api が落ちているとき、一覧の数だけ続けて待たない**（#680 の B1）。
    def test_search_songs_does_not_wait_again_for_themes
      stub_request(:get, singers_url).to_return(status: 503)
      themes = stub_themes
      @tools.call('search_songs', {'query' => 'しまうま'})

      assert_not_requested(themes)
    end

    # 🔴 **期限の切れた一覧を持っているときも同じ**（PR #773 の Codex の P2）。⚠ 古い一覧で役割は付ける。
    def test_search_songs_uses_expired_themes_while_backing_off
      themes = stub_themes

      assert_not_nil(themes_for('ラブリンク'))
      @tools.instance_variable_get(:@lists).each_value {|state| state[:at] = Time.at(0)}
      stub_request(:get, singers_url).to_return(status: 503)

      assert_not_nil(themes_for('ラブリンク'))
      assert_requested(themes, times: 1)
    end

    # ⚠ `/themes` の取り直しに落ちたら、`/series` は取り直しに行かない。
    def test_search_songs_stops_at_the_first_failing_list
      stub_themes

      assert_not_nil(themes_for('ラブリンク'))
      @tools.instance_variable_get(:@lists).each_value {|state| state[:at] = Time.at(0)}
      stub_request(:get, cure_list('themes')).to_return(status: 503)

      assert_not_nil(themes_for('ラブリンク'))
      assert_requested(:get, cure_list('series'), times: 1)
    end

    # 遅いが成功する cure-api（秒は一覧ごと）。
    def stub_slow_lists(seconds)
      {'singers' => SINGERS, 'themes' => THEMES, 'series' => SERIES}.each do |path, body|
        stub_request(:get, cure_list(path)).to_return do
          sleep(seconds.fetch(path, 0))
          {status: 200, body: body.to_json, headers: {'Content-Type' => 'application/json'}}
        end
      end
    end

    # 🔴 **遅いが成功する一覧を順に待っても、合計は上限まで**（#787）。⚠ 上限に届いても曲は返る。
    def test_search_songs_waits_for_the_lists_within_one_budget
      @tools.define_singleton_method(:list_budget) {0.3}
      @tools.define_singleton_method(:report_error) {|error, **_| error}
      stub_slow_lists('singers' => 0.2, 'themes' => 5, 'series' => 5)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = @tools.call('search_songs', {'query' => 'しまうま'})
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      assert_false(result.error?)
      assert_equal([nil], rows(result).map {|row| row['themes']})
      assert_operator(elapsed, :<, 2)
      assert_not_requested(:get, cure_list('series'))
    end

    # 🔴 **ほかの一覧に待ちを使われて切れた一覧は、次の道具で引く**（v1.5.1 のリリース前レビュー）。Sentry へも送らない。
    def test_a_list_cut_by_the_others_is_fetched_next_time
      reported = []
      @tools.define_singleton_method(:list_budget) {0.5}
      @tools.define_singleton_method(:report_error) {|error, **_| reported.push(error)}
      stub_slow_lists('singers' => 0.35, 'themes' => 5, 'series' => 5)
      @tools.call('search_songs', {'query' => 'しまうま'})
      stub_themes

      assert_empty(reported)
      assert_not_nil(themes_for('ラブリンク'))
    end

    # ⚠ 十分に待っても返らない一覧は相手の不調とみなし、しばらく引かない。どの一覧かを残す。
    def test_a_list_that_never_answers_backs_off
      reported = []
      @tools.define_singleton_method(:list_budget) {0.3}
      @tools.define_singleton_method(:report_error) {|error, **_| reported.push(error.message)}
      stub_slow_lists('singers' => 0, 'themes' => 5, 'series' => 5)
      @tools.call('search_songs', {'query' => 'しまうま'})
      stub_themes

      assert_equal(['cure-api: deadline /themes'], reported)
      assert_nil(themes_for('ラブリンク'))
    end

    # ⚠ 待ちを使い切って引かなかった一覧は、次の道具で引く（失敗の印を付けない）。
    def test_a_spent_budget_does_not_back_off
      @tools.define_singleton_method(:remaining_budget) {0}
      @tools.call('search_songs', {'query' => 'しまうま'})

      assert_not_requested(:get, singers_url)
      @tools.singleton_class.send(:remove_method, :remaining_budget)
      stub_themes

      assert_not_nil(themes_for('ラブリンク'))
    end

    # read_news の見出し（`ChatNews` の代わり）。
    class FakeNews
      def find(query)
        return nil unless query.include?('感謝祭')
        return ChatNews::Headline.new(at: '2026-11-16（月）13:35', title: '感謝祭 開催', source: 'A',
          url: 'https://news.example/a')
      end
    end

    class FakeArticle
      attr_reader :urls

      def initialize
        @urls = []
      end

      def read(url)
        @urls.push(url)
        return {title: '感謝祭', text: @text || '本文'}
      end

      attr_writer :text
    end

    # 🔴 **読みに行く先は、見出しに当たった記事の URL だけ**（#654）。
    def test_read_news_reads_only_the_headline_url
      config['/chat/news/enabled'] = true
      article = FakeArticle.new
      tools = ChatTools.new(tracks: TrackRepository.new(track_db), news: FakeNews.new, article:)
      result = tools.call('read_news', {'query' => '感謝祭'})

      assert_equal('本文', rows(result).first['text'])
      assert_equal(['https://news.example/a'], article.urls)
      assert_equal(0, tools.call('read_news', {'query' => 'https://evil.example/'}).count)
      assert_equal(['https://news.example/a'], article.urls)
    end

    # ⚠ 本文がほとんど取れなかったら、別の見出しへ回らせる。
    def test_read_news_notes_a_thin_article
      config['/chat/news/enabled'] = true
      article = FakeArticle.new
      tools = ChatTools.new(tracks: TrackRepository.new(track_db), news: FakeNews.new, article:)

      assert_include(rows(tools.call('read_news', {'query' => '感謝祭'})).first['note'], '別の見出し')
      article.text = 'あ' * ChatTools::THIN_ARTICLE_LENGTH

      assert_nil(rows(tools.call('read_news', {'query' => '感謝祭'})).first['note'])
    end

    # 🔴 **記事が読めないのは外のサイトの都合なので Sentry へ送らない**（#701）。⚠ こちらの不具合は送る。
    def test_an_unreadable_article_is_not_reported
      config['/chat/news/enabled'] = true
      article = FakeArticle.new
      tools = ChatTools.new(tracks: TrackRepository.new(track_db), news: FakeNews.new, article:)
      reported = []
      tools.define_singleton_method(:report_error) {|error, **| reported.push(error.class)}
      [Ginseng::GatewayError.new('Bad response 403'), Timeout::Error.new, NoMethodError.new('bug')].each do |error|
        article.define_singleton_method(:read) {|_url| raise error}

        assert_true(tools.call('read_news', {'query' => '感謝祭'}).error?)
      end

      assert_equal([NoMethodError], reported)
    end

    # 🔴 **SSRF の拒否と pinning の失敗は送る**（外のサイトの都合ではない・#742）。
    def test_a_rejected_article_is_reported
      config['/chat/news/enabled'] = true
      article = FakeArticle.new
      tools = ChatTools.new(tracks: TrackRepository.new(track_db), news: FakeNews.new, article:)
      reported = []
      tools.define_singleton_method(:report_error) {|error, **| reported.push(error.class)}
      errors = [
        Ginseng::GatewayError.rejected_host("Rejected host 'evil.example'"),
        Ginseng::PinningError.new('pinning'),
      ]
      errors.each do |error|
        article.define_singleton_method(:read) {|_url| raise error}

        assert_true(tools.call('read_news', {'query' => '感謝祭'}).error?)
      end

      assert_equal([Ginseng::GatewayError, Ginseng::PinningError], reported)
    end

    # 🔴 **拒否のうち、ドメインが引けない・公開のサイトが http へ落としただけのものは送らない**（外のサイトの都合・#764）。
    def test_a_rejection_on_the_site_side_is_not_reported
      config['/chat/news/enabled'] = true
      article = FakeArticle.new
      tools = ChatTools.new(tracks: TrackRepository.new(track_db), news: FakeNews.new, article:)
      reported = []
      tools.define_singleton_method(:report_error) {|error, **| reported.push(error.class)}
      [:unresolvable_host, ChatArticle::INSECURE_SCHEME].each do |rejection|
        error = Ginseng::GatewayError.rejected_host("Rejected host 'news.example'", rejection)
        article.define_singleton_method(:read) {|_url| raise error}

        assert_true(tools.call('read_news', {'query' => '感謝祭'}).error?)
      end

      assert_equal([], reported)
    end

    def test_read_news_is_an_error_when_news_is_disabled
      config['/chat/news/enabled'] = false

      assert_true(@tools.call('read_news', {'query' => '感謝祭'}).error?)
    end

    # ⚠ LIKE の記号は文字として扱う（`%` で全部に当たらない）。
    def test_search_songs_escapes_like_wildcards
      assert_equal(0, @tools.call('search_songs', {'query' => '%'}).count)
    end

    def test_lookup_precure_matches_any_name
      stub_girls

      assert_equal(['キュアスカイ'], rows(@tools.call('lookup_precure', {'query' => '関根明良'})).map {|row| row['precure']})
      assert_equal(['キュアブラック'], rows(@tools.call('lookup_precure', {'query' => '美墨'})).map {|row| row['precure']})
      assert_equal([], rows(@tools.call('lookup_precure', {'query' => 'キュアミラクル'})))
    end

    # ⚠ **一覧は覚えておく**（毎回 cure-api を引かない）。
    def test_lookup_precure_caches_the_list
      stub_girls
      2.times {@tools.call('lookup_precure', {'query' => 'キュア'})}

      assert_requested(:get, girls_url, times: 1)
    end

    # 🔴 **引けなくても例外を上げない**（モデルには「引けなかった」と返す）。
    def test_a_failure_is_an_error_result
      stub_request(:get, girls_url).to_return(status: 200, body: '<html></html>',
        headers: {'Content-Type' => 'text/html'})
      result = @tools.call('lookup_precure', {'query' => 'キュアスカイ'})

      assert_true(result.error?)
      assert_equal(0, result.count)
    end

    def test_an_unknown_tool_is_an_error_result
      assert_true(@tools.call('drop_tables', {}).error?)
    end

    # ⚠ 全角の空白だけの語は空とみなす（#680 の緑・関係ない人を返していた）。
    def test_lookup_precure_ignores_blank_queries
      stub_girls

      assert_equal([], rows(@tools.call('lookup_precure', {'query' => '　'})))
    end

    # 🔴 **称号を渡さない**（cure-api の `title` は作品名ではない・v1.2.0 のリリース前レビューの赤）。
    def test_lookup_precure_does_not_pass_the_epithet
      stub_girls
      row = rows(@tools.call('lookup_precure', {'query' => 'ロゼッタ'})).first

      assert_equal('キュアロゼッタ', row['precure'])
      assert_false(row.key?('title'))
      assert_false(row.value?('ひだまりポカポカ'))
    end

    # 名前を 2 つ持つ 3 人（cure-api の `/girls` を変身前の名前と声優の組でまとめると、2 行以上はこの 3 組・#707）。
    TWO_FORMS = [
      {girl_name: 'cure_bloom', precure_name: 'キュアブルーム', human_name: '日向 咲', cast_name: '樹元 オリエ'},
      {girl_name: 'cure_egret', precure_name: 'キュアイーグレット', human_name: '美翔 舞', cast_name: '榎本 温子'},
      {girl_name: 'cure_bright', precure_name: 'キュアブライト', human_name: '日向 咲', cast_name: '樹元 オリエ'},
      {girl_name: 'cure_windy', precure_name: 'キュアウィンディ', human_name: '美翔 舞', cast_name: '榎本 温子'},
      {
        girl_name: 'cure_arcana_shadow', precure_name: 'キュアアルカナ・シャドウ', human_name: '森亜 るるか',
        cast_name: '東山 奈央'
      },
      {girl_name: 'cure_arcana', precure_name: 'キュアアルカナ', human_name: '森亜 るるか', cast_name: '東山 奈央'},
    ].freeze

    # 🔴 **同じ人の別の姿は 1 人にまとめ、片方で引いてももう片方を添える**（#707）。
    def test_lookup_precure_joins_the_forms_of_one_person
      stub_girls((GIRLS + TWO_FORMS).to_json)

      arcana = rows(@tools.call('lookup_precure', {'query' => 'アルカナ'}))

      assert_equal(1, arcana.size)
      assert_equal(['キュアアルカナ・シャドウ', 'キュアアルカナ'], arcana.first['forms'])
      assert_equal('森亜 るるか', arcana.first['name'])
      assert_equal(['キュアブルーム', 'キュアブライト'], rows(@tools.call('lookup_precure', {'query' => 'ブライト'})).first['forms'])
      assert_equal(['キュアイーグレット', 'キュアウィンディ'], rows(@tools.call('lookup_precure', {'query' => 'イーグレット'})).first['forms'])
      assert_equal(2, rows(@tools.call('lookup_precure', {'query' => 'キュアブ'})).size)
    end

    # 🔴 **好きなものは同じ人の行を合わせて渡す**（シャドウの行は空・アルカナの行に「アイス」・#675）。
    # ⚠ 載っていない人には `favorites` を付けない。
    def test_lookup_precure_passes_favorites
      with_favorites = TWO_FORMS.map do |girl|
        case girl[:girl_name]
        when 'cure_arcana' then girl.merge(favorites: ['アイス'])
        when 'cure_arcana_shadow' then girl.merge(favorites: [])
        else girl
        end
      end
      black = GIRLS.first.merge(favorites: ['ラクロス', ' チョコ ', ''])
      stub_girls(([black] + GIRLS.drop(1) + with_favorites).to_json)

      assert_equal(['アイス'], rows(@tools.call('lookup_precure', {'query' => 'シャドウ'})).first['favorites'])
      assert_equal(['ラクロス', 'チョコ'], rows(@tools.call('lookup_precure', {'query' => 'ブラック'})).first['favorites'])
      assert_false(rows(@tools.call('lookup_precure', {'query' => 'スカイ'})).first.key?('favorites'))
    end

    # 🔴 **名乗りは引いた姿のものだけ、テーマカラー・モチーフは同じ人の別の姿から補う**（#738・cure-api#400）。
    # ⚠ 空（`null`・空白）の人には付けない。
    def test_lookup_precure_passes_catchphrase_color_and_motif
      with_facts = TWO_FORMS.map do |girl|
        case girl[:girl_name]
        when 'cure_bloom' then girl.merge(catchphrase: '輝く金の花！ キュアブルーム！', color: 'ピンク', motif: '花')
        when 'cure_bright' then girl.merge(catchphrase: '天空に満ちる月！ キュアブライト！', color: nil, motif: ' ')
        else girl
        end
      end
      sky = GIRLS[1].merge(catchphrase: nil, color: '', motif: nil)
      stub_girls(([GIRLS.first, sky] + GIRLS.drop(2) + with_facts).to_json)

      bright = rows(@tools.call('lookup_precure', {'query' => 'ブライト'})).first

      assert_equal('天空に満ちる月！ キュアブライト！', bright['catchphrase'])
      assert_equal('ピンク', bright['color'])
      assert_equal('花', bright['motif'])
      assert_equal('輝く金の花！ キュアブルーム！', rows(@tools.call('lookup_precure', {'query' => 'ブルーム'})).first['catchphrase'])
      row = rows(@tools.call('lookup_precure', {'query' => 'スカイ'})).first

      ['catchphrase', 'color', 'motif'].each {|key| assert_false(row.key?(key))}
    end

    # 🔴 **真琴の感想を添える**（#762）。⚠ 別の姿で引いても同じ人のものを添え、原稿に無い人には付けない。
    def test_lookup_precure_passes_impressions
      stub_girls((GIRLS + TWO_FORMS).to_json)
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'impressions.yaml')
        File.write(path, {'cure_bloom' => {'text' => '感想', 'if_asked' => ['事実'], 'note' => '決まり', 'basis' => '控え'}}.to_yaml)
        tools = ChatTools.new(impressions: Impressions.new(path))
        bright = rows(tools.call('lookup_precure', {'query' => 'ブライト'})).first

        assert_equal(['感想', ['事実'], '決まり'], bright.values_at('impression', 'if_asked', 'note'))
        assert_false(bright.key?('basis'))
        assert_false(rows(tools.call('lookup_precure', {'query' => 'スカイ'})).first.key?('impression'))
      end
    end

    # ⚠ 姿が 1 つの人には `forms` を付けない。⚠ 変身前の名前か声優が空の行はまとめない（取り違えない）。
    def test_lookup_precure_keeps_single_forms_apart
      stub_girls((GIRLS + [
        {girl_name: 'cure_a', precure_name: 'キュアエー', human_name: '', cast_name: '同じ 声'},
        {girl_name: 'cure_b', precure_name: 'キュアビー', human_name: '', cast_name: '同じ 声'},
      ]).to_json)

      assert_false(rows(@tools.call('lookup_precure', {'query' => 'スカイ'})).first.key?('forms'))
      assert_equal(['キュアエー', 'キュアビー'], rows(@tools.call('lookup_precure', {'query' => '同じ声'})).map {|row| row['precure']})
    end

    # 🔴 **期限が切れた後の取り直しに落ちても、前に引けた一覧を使う**（v1.2.0 のリリース前レビューの黄）。
    def test_a_stale_list_is_used_when_refetching_fails
      stub_girls
      @tools.call('lookup_precure', {'query' => 'スカイ'})
      @tools.instance_variable_get(:@lists)['girls'][:at] = Time.now - ChatTools::GIRLS_TTL - 1
      stub_request(:get, girls_url).to_return(status: 503)
      result = @tools.call('lookup_precure', {'query' => 'スカイ'})

      assert_false(result.error?)
      assert_equal(['キュアスカイ'], rows(result).map {|row| row['precure']})
    end

    # 🔴 **ニュースを切っている間は `read_news` を渡さない**（v1.2.0 のリリース前レビューの黄）。
    def test_definitions_drop_read_news_while_news_is_disabled
      config['/chat/news/enabled'] = true

      assert_includes(ChatTools.definitions.map {|definition| definition[:name]}, 'read_news')
      config['/chat/news/enabled'] = false

      assert_not_include(ChatTools.definitions.map {|definition| definition[:name]}, 'read_news')
      assert_includes(ChatTools.definitions.map {|definition| definition[:name]}, 'lookup_precure')
    end

    # 🔴 **引けなかったら、しばらく cure-api を引きに行かない**（#680 の B1）。⚠ そのあいだは Sentry へ送らない。
    def test_a_failure_backs_off
      stub_request(:get, girls_url).to_return(status: 503)

      assert_true(@tools.call('lookup_precure', {'query' => 'キュアスカイ'}).error?)
      assert_true(@tools.call('lookup_precure', {'query' => 'キュアスカイ'}).error?)
      assert_requested(:get, girls_url, times: 1)
    end

    # ⚠ 外の口は短く待ち、リトライしない（#680 の B1）。
    def test_the_default_http_waits_briefly
      http = ChatTools.new.send(:http)

      assert_equal(config['/chat/lookup/timeout'], http.timeout)
      assert_equal(0, http.retry_limit)
    end
  end
end
