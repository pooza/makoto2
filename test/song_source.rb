require 'tmpdir'

module Makoto
  # 曲紹介の本文（#16）。🔴 **完了条件の「紹介文が `kind` に応じて破綻しない」を
  # ここで見る**（⚠ **各 `kind` のサンプルで確認する**）。
  class SongSourceTest < TestCase
    def setup
      super
      @repository = MessageRepository.new(corpus_db)
      @tracks = TrackRepository.new(track_db)
    end

    def song(seed = 20_261_104)
      return Song.new(repository: @repository, tracks: @tracks, random: Random.new(seed))
    end

    def source(seed = 20_261_104)
      return song(seed).source
    end

    def jst(month, day, hour = 12, year: 2026)
      return Time.new(year, month, day, hour, 0, 0, '+09:00')
    end

    # その日の枠の列。⚠ **枠の本数と時刻は設定が正本**なので、テストに焼かない。
    def slots(date)
      return song.timetable.times(date)
    end

    # 前置きの原稿を足す。⚠ **季節も日付も持たないので段 5（無指定）に入る。**
    # ⚠ **戻り値は本文の一覧**（`create` は id を返す）。
    def add_prefixes(count, type: nil, label: '前置き')
      return Array.new(count) do |i|
        body = "#{label} #{i}"
        @repository.create(type: type || config['/song/type'], body: body)
        body
      end
    end

    # 1 か月ぶんの枠（⚠ **束ごとの出方を見るのに十分な本数**）。
    def month_of_slots
      return (1..30).flat_map {|day| slots(Date.new(2026, 9, day))}
    end

    # 🔴 **引いただけでは履歴に書かない**（#41）。
    #
    # ⚠⚠ **下見（`makoto song preview`）はここを通る**ので、⚠ **引いた時点で書くと
    # 読むだけのつもりの下見が、次に出る曲を変える。**
    def test_drawing_alone_does_not_touch_the_history
      subject = song
      subject.source.call(jst(9, 1))

      assert_equal(0, subject.history.count)
    end

    # 🔴 **出せたと言われて初めて書く**（→ `PostingJob#notify`）。
    def test_posted_records_the_song_that_went_out
      expected = Song.new(repository: @repository, tracks: @tracks, random: Random.new(20_261_104))
        .lottery.draw
      subject = song
      subject.source.call(jst(9, 1))
      subject.source.posted(jst(9, 1))

      assert_equal([expected[:dedupe_key]], subject.history.recent_keys)
    end

    # 🔴 **どの曲を出したかがログに残ること**（#284）。
    #
    # ⚠⚠ **投稿のログは `status_id` しか持たない**ので、**「履歴がその曲で伸びたか」を
    # ログだけでは言えなかった。**⚠ **鍵は `track_history` に書く値と同じ `dedupe_key`**
    # なので、🔴 **ログの行と表の行を突き合わせられる。**
    def test_posted_logs_the_track
      expected = Song.new(repository: @repository, tracks: @tracks, random: Random.new(20_261_104))
        .lottery.draw
      payloads = []
      logger = Object.new
      [:info, :warn, :debug, :error].each do |name|
        logger.define_singleton_method(name) do |payload|
          payloads.push(payload) if name == :info
          return nil
        end
      end
      subject = song.source
      subject.instance_variable_set(:@logger, logger)
      subject.call(jst(9, 1))
      subject.posted(jst(9, 1))

      assert_equal([expected[:dedupe_key]], payloads.map {|payload| payload[:dedupe_key]})
    end

    # ⚠ **引いていない枠では何も出さない**（#284）。🔴 **「出した」と読める行を
    # 出さないこと自体が、`posted` の約束**（→ 下記）。
    def test_posted_logs_nothing_for_a_slot_it_did_not_draw
      payloads = []
      logger = Object.new
      [:info, :warn, :debug, :error].each do |name|
        logger.define_singleton_method(name) do |payload|
          payloads.push(payload) if name == :info
          return nil
        end
      end
      subject = song.source
      subject.instance_variable_set(:@logger, logger)
      subject.call(jst(9, 1))
      subject.posted(jst(9, 2))

      assert_empty(payloads)
    end

    # ⚠ **枠が食い違えば書かない。**⚠⚠ **`tick` は重なりうる**ので、**`call` と
    # `posted` のあいだに別の枠が割り込むことがある** — 🔴 **1 本書き漏らすほうが、
    # 違う曲を「出した」と覚えるより害が小さい。**
    def test_posted_ignores_a_slot_it_did_not_draw
      subject = song
      subject.source.call(jst(9, 1))
      subject.source.posted(jst(9, 2))

      assert_equal(0, subject.history.count)
      subject.source.posted(jst(9, 1))

      assert_equal(1, subject.history.count)
    end

    # 🔴 **枠が重なっても両方とも残る**（Codex の P2）。
    #
    # ⚠⚠ **`tick` は重なりうる**ので、**12:00 の投稿が飛んでいるあいだに 19:00 の枠が
    # `call` を通りうる**（`PostingJob#claim` は新しい枠を通す）。⚠ **直前の 1 つしか
    # 覚えないと、先に返ってきた 12:00 が 19:00 のぶんを消し、両方とも履歴に残らない。**
    def test_two_slots_in_flight_are_both_recorded
      subject = song
      subject.source.call(jst(9, 1, 12))
      subject.source.call(jst(9, 1, 19))
      subject.source.posted(jst(9, 1, 12))
      subject.source.posted(jst(9, 1, 19))

      assert_equal(2, subject.history.count)
    end

    # ⚠ **同じ枠を 2 回言われても 1 本しか書かない**（`PostingJob#claim` の裏側）。
    def test_posted_records_once
      subject = song
      subject.source.call(jst(9, 1))
      subject.source.posted(jst(9, 1))
      subject.source.posted(jst(9, 1))

      assert_equal(1, subject.history.count)
    end

    # 🔴 **出した曲は次の抽選から外れる**（#41 の完了条件）。
    def test_the_song_that_went_out_is_not_drawn_again
      subject = song
      subject.source.call(jst(9, 1))
      subject.source.posted(jst(9, 1))
      key = subject.history.recent_keys.first

      assert_not_include(
        Array.new(50) {subject.lottery.draw[:dedupe_key]},
        key,
      )
    end

    # ⚠⚠ **前置きが 0 件でも壊れない。**🔴 **原稿を書く前から機能として成立する**
    # （**曲だけを出す**）。
    def test_without_a_prefix_the_song_stands_alone
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      text = subject.call(jst(9, 1))

      assert_not_nil(text)
      assert_equal('♪', text.lines.first[0])
      assert_not_include(text, "\n\n")
      # 🔴 **黙った成功にしない**（#313）。
      assert_equal(['no prefix'], logged.map {|payload| payload[:message]})
    end

    # ⚠⚠ **行が引けても本文が空なら鳴らす**（Codex の P2）。🔴 **`makoto message add` は
    # 空の本文を弾かない**ので、**投稿は曲だけになる。**
    def test_a_blank_prefix_is_logged_as_missing
      @repository.create(type: config['/song/type'], body: '')
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      text = subject.call(jst(9, 1))

      assert_equal('♪', text.lines.first[0])
      assert_equal(['no prefix'], logged.map {|payload| payload[:message]})
    end

    # ⚠ **前置きが引ければ何も出さない**（平常日に鳴らない）。
    def test_a_prefix_logs_nothing
      add_prefixes(4)
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      subject.call(jst(9, 1))

      assert_empty(logged)
    end

    # ⚠ **下見（`compose`）は鳴らさない**（何十枠も組むのでログを汚さない）。
    def test_compose_does_not_log_a_missing_prefix
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      subject.compose(jst(9, 1))

      assert_empty(logged)
    end

    # ⚠ **本文の最後は URL**（→ プレビューカードは SNS 側の機能）。
    def test_the_last_line_is_the_url
      assert_match(%r{\Ahttps://music\.apple\.com/test/track/}, source.call(jst(9, 1)).lines.last.chomp)
    end

    # ⚠⚠ **断りの後ろは 1 行アキ**（#122・`TrackPresenter` と同じ形）。
    def test_the_prefix_is_followed_by_a_blank_line
      add_prefixes(4)
      lines = source.call(jst(9, 1)).lines.map(&:chomp)

      assert_match(/\A前置き \d\z/, lines.first)
      assert_equal('', lines[1])
      assert_equal('♪', lines[2][0])
    end

    # 🔴 **同じ日の枠どうしが同じ前置きにならない**（#292 で 1 日 3 本）。
    # ⚠⚠ **日付だけで送るとここが揃う。**⚠ **枠は設定から取る**（本数を焼かない）。
    def test_the_slots_of_a_day_differ
      add_prefixes(6)
      prefixes = slots(Date.new(2026, 9, 1)).map {|time| source.prefix(time)}

      assert_equal(3, prefixes.size)
      assert_equal(prefixes.size, prefixes.uniq.size)
    end

    # ⚠ **連日でも続かない**（通し番号が枠ごとに 1 進む）。
    def test_no_repeat_across_consecutive_slots
      add_prefixes(6)
      prefixes = (1..7).flat_map do |day|
        slots(Date.new(2026, 9, day)).map {|time| source.prefix(time)}
      end

      assert_equal([], prefixes.each_cons(2).select {|a, b| a == b})
    end

    # ⚠⚠ **出ない前置きを作らない。**
    #
    # 🔴 **2 周ぶんの窓で見る**（⚠ **どの日から数え始めても、必ず 1 周まるごとが
    # 入る**）。⚠⚠ **「連続する 6 枠で全件」にはならない** — **周の境目は通し番号で
    # 決まるので、任意の日から 6 枠を切ると 2 つの周にまたがる**（規則そのものは
    # `RotationTest#test_one_cycle_covers_every_record` が見る）。
    def test_every_prefix_comes_up
      bodies = add_prefixes(6)
      picked = (1..6).flat_map do |day|
        slots(Date.new(2026, 9, day)).map {|time| source.prefix(time)}
      end

      assert_equal(bodies.sort, picked.uniq.sort)
    end

    # 🔴 **`kind` の前置きは「共通 ＋ その `kind` の type」から引く**（#293）。
    # ⚠ **共通はどの曲にも合う文なので、種類別を書いた `kind` でも候補に残る。**
    def test_a_kind_draws_from_the_common_and_its_own
      common = add_prefixes(3)
      scores = add_prefixes(3, type: 'song_bgm', label: '劇伴')
      picked = month_of_slots.map {|time| source.prefix(time, kind: 'bgm')}

      assert_empty(picked - common - scores)
      assert(picked.intersect?(scores))
      assert(picked.intersect?(common))
    end

    # ⚠⚠ **他の `kind` の前置きは付かない**（**劇伴の前置きが歌の曲に付かない**）。
    def test_a_kind_never_draws_another_kinds_own
      add_prefixes(3)
      scores = add_prefixes(3, type: 'song_bgm', label: '劇伴')
      picked = month_of_slots.map {|time| source.prefix(time, kind: 'vocal')}

      refute(picked.intersect?(scores))
    end

    # 🔴 **種類別が 0 本なら共通だけ**（**書き分ける前の形より悪くならない**）。
    # ⚠ **書いていない `kind` も共通だけ。**
    def test_falls_back_to_the_common
      common = add_prefixes(3)
      add_prefixes(3, type: 'song_bgm', label: '劇伴')

      ['karaoke', 'nosuch', nil].each do |kind|
        picked = month_of_slots.map {|time| source.prefix(time, kind: kind)}

        assert_empty(picked - common, kind.inspect)
      end
    end

    # 🔴 **曲の `kind` が枠ごとに変わっても、同じ前置きが続けて出ない**（#293・Codex の P2）。
    # ⚠⚠ **共通を種類別の束に混ぜると、束が変わった枠で同じ共通の前置きが別の位置から
    # 選ばれ、隣り合う枠で続く。**🔴 **共通の前置きどうしの間隔も `Rotation` の保証
    # （最短 n/2 枠）を下回らない。**
    def test_switching_kinds_keeps_the_spacing
      common = add_prefixes(4)
      add_prefixes(4, type: 'song_bgm', label: '劇伴')
      add_prefixes(4, type: 'song_vocal', label: '歌')
      kinds = ['vocal', 'bgm', 'karaoke']
      picked = month_of_slots.each_with_index.map do |time, i|
        source.prefix(time, kind: kinds[i % kinds.size])
      end

      assert_equal([], picked.each_cons(2).select {|a, b| a == b})
      common.each do |body|
        gaps = picked.each_index.select {|i| picked[i] == body}.each_cons(2).map {|a, b| b - a}

        assert(gaps.all? {|gap| gap >= common.size / 2}, "#{body}: #{gaps}")
      end
    end

    # 🔴 **本文の前置きは、引いた曲の `kind` の束から来る**（#293）。⚠⚠ **曲を引く前に
    # 前置きを選ぶと、ここが食い違う。**
    def test_compose_matches_the_prefix_to_the_drawn_kind
      add_prefixes(2)
      add_prefixes(2, type: 'song_bgm', label: '劇伴')
      add_prefixes(2, type: 'song_vocal', label: '歌')
      allowed = {'song' => song.kind_types.keys, 'song_bgm' => ['bgm'],
                 'song_vocal' => ['vocal', 'tv_size']}
      entries = month_of_slots.filter_map {|time| source.compose(time)}

      assert_false(entries.empty?)
      entries.each do |entry|
        type = entry[:prefix][:type]

        assert_include(allowed.fetch(type), entry[:track][:kind].to_s, type)
        assert(entry[:text].start_with?(entry[:prefix][:body]))
      end
    end

    # 🔴 **MV のある曲は MV のリンクにする**（#498）。⚠ **実物の表で、盤違いの 2 行（1001 / 1002）とも当たる。**
    def test_a_track_with_a_video_links_to_the_video
      url = 'https://music.apple.com/jp/music-video/test/1'
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, MusicVideos::FILE), [{'name' => 'しまうまグルグル', 'url' => url}].to_yaml)
        subject = video_source(-> {MusicVideos.new(dir)})

        [1001, 1002].each do |id|
          track = @tracks.dataset.first(id: id)
          original = track[:url]
          text = subject.presenter(track).to_s

          assert_equal(url, text.lines.last)
          # ⚠ **元の行は書き換えない**（履歴に書く行と同じもの）。
          assert_equal(original, track[:url])
        end
        assert_not_equal(url, subject.presenter(@tracks.dataset.first(id: 1003)).to_s.lines.last)
      end
    end

    # ⚠⚠ **表が読めなければ音源に倒す。**🔴 **投稿は止めない**が、**警告は残す。**
    def test_an_unreadable_video_table_falls_to_the_track
      [Ginseng::ValidateError, Errno::EISDIR, Errno::EACCES, TypeError].each do |error|
        subject = video_source(-> {raise error, 'broken'})
        logged = []
        subject.define_singleton_method(:logger) {Recorder.new(logged)}
        track = @tracks.dataset.first(id: 1001)

        assert_equal(track[:url], subject.presenter(track).to_s.lines.last, error.name)
        assert_equal('video table unreadable', logged.first[:message])
        assert_equal(error.name, logged.first[:error_class])
      end
    end

    # 🔴 **語りのトラックには共通だけ**（#298）。⚠⚠ **種類が `vocal` でも歌向けは付かない。**
    # ⚠ **語りでない曲はこれまでどおり種類別にも当たる。**
    def test_a_spoken_track_draws_from_the_common_only
      common = add_prefixes(3)
      add_prefixes(3, type: 'song_vocal', label: '歌')
      add_prefixes(3, type: 'song_bgm', label: '劇伴')
      subject = spoken_source(-> {SpokenStub.new {|track| track[:kind] == 'vocal'}})
      entries = month_of_slots.filter_map {|time| subject.compose(time)}
      spoken, others = entries.partition {|entry| entry[:spoken]}

      assert_false(spoken.empty?)
      spoken.each do |entry|
        assert_equal('vocal', entry[:track][:kind])
        assert_include(common, entry[:prefix][:body])
      end
      assert(others.any? {|entry| entry[:prefix][:type] == 'song_bgm'})
    end

    # 🔴 **実物の表で当たること**（`dedupe_key` の突き合わせ ＝ **盤違いも同じ曲**）。
    # ⚠ フィクスチャの `しまうまグルグル` は 2 行（1001 / 1002）。
    def test_the_table_matches_the_drawn_row
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, SpokenTracks::FILE), [{'name' => 'しまうまグルグル'}].to_yaml)
        subject = spoken_source(-> {SpokenTracks.new(dir)})

        [1001, 1002].each {|id| assert_true(subject.spoken?(@tracks.dataset.first(id: id)))}
        assert_false(subject.spoken?(@tracks.dataset.first(id: 1003)))
      end
    end

    # ⚠⚠ **表が読めなければ全部を共通だけにする**（**どの曲にも外さない側へ倒す**）。
    # 🔴 **投稿は止めない**が、**警告は残す。**
    def test_an_unreadable_table_falls_to_the_common
      common = add_prefixes(3)
      add_prefixes(3, type: 'song_vocal', label: '歌')
      subject = spoken_source(-> {raise Ginseng::ValidateError, 'broken'})
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      entry = subject.compose(jst(9, 1))

      assert_true(entry[:spoken])
      assert_include(common, entry[:prefix][:body])
      assert_equal('spoken table unreadable', logged.first[:message])
    end

    # 🔴 **ファイルシステムの例外でも枠を落とさない**（#312）。⚠⚠ **表がディレクトリ・権限 0000。**
    def test_a_filesystem_error_falls_to_the_common
      common = add_prefixes(3)
      [Errno::EISDIR, Errno::EACCES, TypeError].each do |error|
        subject = spoken_source(-> {raise error, 'broken'})
        logged = []
        subject.define_singleton_method(:logger) {Recorder.new(logged)}
        entry = subject.compose(jst(9, 1))

        assert_true(entry[:spoken], error.name)
        assert_include(common, entry[:prefix][:body])
        # ⚠⚠ **どの例外だったかがログに残る**（ロガーは例外のクラス名を潰す・Codex の P2）。
        assert_equal(error.name, logged.first[:error_class])
      end
    end

    # 🔴 **同じ枠なら何度呼んでも同じ前置き**（状態を持たない）。⚠ **落ちて戻って
    # きても・別の箱で下見しても同じ**（→ docs/health.md「投稿の欠落は詰めない」）。
    def test_the_same_slot_gives_the_same_prefix
      add_prefixes(5)

      assert_equal(source.prefix(jst(9, 1, 12)), source(1).prefix(jst(9, 1, 12)))
    end

    # ⚠ **枠の外では何も返さない**（枠の番号が出ない）。
    #
    # ⚠⚠ **「枠の外」は 12:00〜19:01 の外**であって、**枠の頭の外ではない**
    # （`Timetable#index_at` は幅で答える）。🔴 **枠の頭かどうかを見るのは
    # `PostingJob#due_slot`** — ⚠ **こちらは呼ばれた時刻がどの枠に属するかだけを見る。**
    def test_outside_the_slots_nothing_is_posted
      assert_nil(source.call(jst(9, 1, 9)))
      assert_nil(source.prefix(jst(9, 1, 21)))
    end

    # ⚠ **枠の中なら、頭でなくてもその枠の前置きになる**（上記の帰結）。
    def test_a_time_inside_the_slot_belongs_to_that_slot
      add_prefixes(6)

      assert_equal(source.prefix(jst(9, 1, 12)), source.prefix(jst(9, 1, 15)))
      assert_equal(source.prefix(jst(9, 1, 19)), source(1).prefix(jst(9, 1, 19)))
    end

    # 🔴 **劇伴はアルバム名を主役にする**（#16）。⚠⚠ **`bgm` の名義は作曲家**なので、
    # ⚠ **どのシリーズの曲かはアルバム名にしか書いていない。**
    def test_the_soundtrack_shows_its_album
      track = @tracks.dataset.first(kind: 'bgm')
      lines = source.presenter(track).to_s.lines.map(&:chomp)

      assert_equal("♪ #{track[:name]}", lines[0])
      assert_equal(track[:collection_name], lines[1])
      assert_equal(track[:artist_name], lines[2])
    end

    # ⚠ **歌はアルバム名を出さない**（名義が歌手そのものなので文脈が足りている）。
    def test_the_vocal_track_does_not_show_its_album
      track = @tracks.dataset.first(kind: 'vocal')

      assert_not_include(source.presenter(track).to_s, track[:collection_name])
    end

    # ⚠⚠ **設定を消せばどの kind でも出さない**（#77）。
    def test_the_album_line_can_be_turned_off
      config['/song/collection_kinds'] = []
      track = @tracks.dataset.first(kind: 'bgm')

      assert_not_include(song.source.presenter(track).to_s, track[:collection_name])
    end

    # 🔴 **括弧書きは落とさない**（#119）。⚠⚠ **`(オリジナル・カラオケ)` `(TVサイズ)` は、
    # その行が何なのかを言っている唯一の手掛かり** — ⚠ **ライブは落とすが日常は残す。**
    def test_the_brackets_survive
      track = @tracks.dataset.first(kind: 'karaoke', id: 1007)

      assert_include(source.presenter(track).to_s, '(オリジナル・カラオケ)')
    end

    # ⚠ **名義は出す**（#121）。⚠⚠ **ライブは自分名義を隠すが、日常はどの歌手の曲かが情報。**
    def test_the_credit_is_shown
      track = @tracks.dataset.first(kind: 'vocal')

      assert_include(source.presenter(track).to_s, track[:artist_name])
    end

    # 🔴 **#16 の完了条件そのもの。**⚠⚠ **母集合に居るすべての `kind` で本文が組める
    # こと**（⚠ **行が欠けない・空行が挟まらない・URL で終わる**）。
    def test_every_kind_builds_a_sound_text
      kinds = @tracks.count_by_kind(song.lottery.candidates).keys

      assert_not_empty(kinds)
      kinds.each do |kind|
        track = song.lottery.candidates.first(kind: kind)
        text = source.presenter(track, '前置き').to_s

        assert_equal(['前置き', ''], text.lines.first(2).map(&:chomp), kind)
        assert_equal(track[:url], text.lines.last.chomp, kind)
        assert_not_include(text.lines[2..].join, "\n\n", kind)
      end
    end

    # 🔴 **ライブが持つ日は黙る**（Codex の P1）。⚠⚠ **11/4 は `live-open` が 12:00 で
    # こちらの 1 本目とまったく同じ時刻**、⚠ **`live` の進行が 12:02〜20:00 なので
    # 2 本目の 19:00 もその中。**🔴 **時刻をずらしても解けない。**
    def test_silent_on_the_live_day
      assert_true(source.quiet?(jst(11, 4, 12)))
      assert_nil(source.call(jst(11, 4, 12)))
      assert_nil(source.call(jst(11, 4, 19)))
    end

    # 🔴 **正しく黙ったことがログに残る**（#277）。⚠ **どの type で黙ったかまで。**
    def test_a_quiet_day_is_logged
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      subject.call(jst(11, 4, 12))
      subject.call(jst(11, 3, 19))

      assert_equal(['quiet day', 'quiet day'], logged.map {|payload| payload[:message]})
      assert_equal('2026-11-04T03:00:00Z', logged.first[:slot])
      assert_equal('quiet', logged.first[:phase])
      assert_equal(['live_open', 'live_close'], logged.first[:types])
      assert_equal(['live_eve'], logged.last[:types])
    end

    # ⚠ **平常日・枠の外・下見では鳴らさない。**
    def test_an_ordinary_day_logs_no_quiet_day
      add_prefixes(3)
      subject = source
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}
      subject.call(jst(9, 1, 12))
      subject.call(jst(11, 4, 9))
      subject.compose(jst(11, 4, 12))

      assert_empty(logged)
    end

    # ⚠ **前日増量の日も黙る**（`live-eve` が 12:00〜20:00 の毎正時）。
    def test_silent_on_the_eve
      assert_true(source.quiet?(jst(11, 3, 12)))
      assert_nil(source.call(jst(11, 3, 19)))
    end

    # ⚠⚠ **予告だけの日は黙らない**（10:00 なのでぶつからない）。
    # 🔴 **黙るのは「ライブの枠が持つ日」だけ**で、記念日そのものではない。
    def test_the_announcement_days_still_get_a_song
      assert_false(source.quiet?(jst(11, 1, 12)))
      assert_not_nil(source.call(jst(11, 1, 12)))
      assert_not_nil(source.call(jst(11, 2, 19)))
    end

    def test_an_ordinary_day_is_not_quiet
      assert_false(source.quiet?(jst(9, 1, 12)))
    end

    # ⚠ **設定を消せば黙らない**（#77）。⚠⚠ **ただし消すのは枠をライブの外へ
    # 動かしたときだけ。**
    def test_the_gate_can_be_emptied
      config['/song/quiet_types'] = []

      assert_false(song.source.quiet?(jst(11, 4, 12)))
      assert_not_nil(song.source.call(jst(11, 4, 12)))
    end

    # 🔴 **見るのは許可リストで絞る前の予約**（⚠⚠ **`anniversary_types_on` は自分の
    # type（`song`）で絞るので、ライブの予約が 1 件も見えない**）。
    def test_the_gate_looks_past_its_own_allow_list
      assert_empty(song.selector.anniversary_types_on(Date.new(2026, 11, 4)))
      assert_include(song.selector.reserved_types_on(Date.new(2026, 11, 4)), 'live_open')
    end

    # 🔴 **引けなかったら黙らない。**⚠⚠ **`PostingJob` は「本文が無い」を `debug` に
    # しか書かない** — ⚠ **曲紹介は毎日出る枠**なので、**引けないのは異常。**
    def test_an_empty_pool_leaves_a_warning
      subject = SongSource.new(
        lottery: EmptyLottery.new,
        prefixes: SongSource::Prefixes.of(song.selector),
        timetable: song.timetable,
      )
      logged = []
      subject.define_singleton_method(:logger) {Recorder.new(logged)}

      assert_nil(subject.call(jst(9, 1)))
      assert_equal([{post: 'song', message: 'no track to introduce'}], logged)
    end

    # MV の表を差し替えた本物の組み立て（#498）。
    def video_source(videos)
      subject = song
      return SongSource.new(
        lottery: subject.lottery,
        prefixes: SongSource::Prefixes.of(subject.selector, subject.kind_selectors),
        timetable: subject.timetable,
        presentation: SongSource::Presentation.of(subject.collection_kinds, videos: videos),
        quiet_types: subject.quiet_types,
      )
    end

    # 語りのトラックの表を差し替えた本物の組み立て（#298）。
    def spoken_source(spoken)
      subject = song
      return SongSource.new(
        lottery: subject.lottery,
        prefixes: SongSource::Prefixes.of(subject.selector, subject.kind_selectors, spoken: spoken),
        timetable: subject.timetable,
        presentation: SongSource::Presentation.of(subject.collection_kinds),
        quiet_types: subject.quiet_types,
      )
    end

    # ⚠ **どの曲を語りとみなすかだけを差し替える**（`SpokenTracks#include?` と同じ口）。
    class SpokenStub
      def initialize(&block)
        @block = block
      end

      def include?(track)
        return @block.call(track)
      end
    end

    # 曲を 1 つも持たない抽選。⚠ **母集合が空**（設定の誤りは `TrackLottery` が例外）。
    class EmptyLottery
      def draw(_records = nil)
        return nil
      end
    end

    # ⚠ **警告が出たことだけを見る**（ログの置き場と書式には依存しない）。
    class Recorder
      def initialize(logged)
        @logged = logged
      end

      def warn(payload)
        return @logged.push(payload)
      end

      def info(payload)
        return @logged.push(payload)
      end
    end
  end
end
