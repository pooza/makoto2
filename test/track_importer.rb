require 'tmpdir'

module Makoto
  class TrackImporterTest < TestCase
    def test_import_counts
      counts = TrackImporter.new(track_fixture_dir, db: empty_db, soundtrack: soundtrack_without_singers).exec

      assert_equal(12, counts[:track])
      assert_equal(4, counts[:live])
      # ⚠ 行数と曲数は一致しない。名義違い・盤違いの同一曲があるため。
      assert_equal(8, counts[:unique])
      assert_equal(2, counts[:live_unique])
    end

    def test_columns_are_mapped
      row = track_db[:track][id: 1001]

      assert_equal('しまうまグルグル', row[:name])
      assert_equal('テスト歌手', row[:artist_name])
      assert_equal('テストアルバム A', row[:collection_name])
      assert_equal(Date.new(2013, 5, 29), row[:release_date])
      assert_equal(108_000, row[:duration])
      assert_equal('https://music.apple.com/test/track/1001', row[:url])
      assert_equal('vocal', row[:kind])
    end

    # ⚠ 何度実行しても同じ結果になること。id は iTunes の trackId をそのまま使う。
    def test_import_is_idempotent
      db = empty_db
      first = TrackImporter.new(track_fixture_dir, db: db, soundtrack: soundtrack_without_singers).exec
      second = TrackImporter.new(track_fixture_dir, db: db, soundtrack: soundtrack_without_singers).exec

      assert_equal(first, second)
      assert_equal(12, db[:track].count)
    end

    # ⚠ ライブ用の定義から外れた曲にフラグが残らないこと。
    def test_live_flag_is_rebuilt
      db = track_db
      db[:track].where(id: 1009).update(live: true)
      TrackImporter.new(track_fixture_dir, db: db, soundtrack: soundtrack_without_singers).exec

      assert_equal(4, db[:track].where(live: true).count)
      assert_false(db[:track][id: 1009][:live])
    end

    # ⚠ 1 曲の日付が壊れていても投入そのものは通す。
    def test_broken_release_date_does_not_stop_import
      row = track_db[:track][id: 1010]

      assert_nil(row[:release_date])
      assert_equal('日付が壊れている曲', row[:name])
    end

    # ⚠ **別名表だけを足した一時ディレクトリで見る**（`with_corrections` と同じ形）。
    def with_aliases(entries)
      Dir.mktmpdir do |dir|
        [TrackImporter::DAILY, TrackImporter::LIVE].each do |name|
          FileUtils.cp(File.join(track_fixture_dir, name), File.join(dir, name))
        end
        File.write(File.join(dir, TrackAliases::FILE), entries.to_yaml)
        yield dir
      end
    end

    def alias_entry(*names)
      return {'names' => names, 'noticed' => Date.new(2026, 9, 7), 'reason' => 'テスト'}
    end

    # 🔴 **表記が違う 2 曲を同じ鍵に寄せる**（#123）。
    #
    # ⚠ **フィクスチャの 2 曲に意味は無い**（漢字・かなの実例は `seed/` のほう）。
    # **表の形が効くことだけを見る。**
    def test_an_alias_folds_the_dedupe_key
      with_aliases([alias_entry('しまうまグルグル', 'テストのうた My True Love!')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal(db[:track][id: 1001][:dedupe_key], db[:track][id: 1003][:dedupe_key])
      end
    end

    # 🔴 **曲名は 1 文字も変えない**（⚠⚠ **訂正表との決定的な違い** — **どちらも正しい表記**）。
    def test_an_alias_does_not_touch_the_name
      with_aliases([alias_entry('しまうまグルグル', 'テストのうた My True Love!')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal('しまうまグルグル', db[:track][id: 1001][:name])
        assert_equal('テストのうた My True Love!', db[:track][id: 1003][:name])
      end
    end

    # ⚠ **先頭が代表**（🔴 **どちらに寄るかが決まっていること**）。
    def test_the_first_name_wins
      with_aliases([alias_entry('テストのうた My True Love!', 'しまうまグルグル')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal(
          TrackImporter.normalize('テストのうた My True Love!'),
          db[:track][id: 1001][:dedupe_key],
        )
      end
    end

    # 🔴 **1 行も当たらない表記は片付けの合図**（⚠⚠ **訂正表の `fixed` と同じ**）。
    # ⚠ **黙ると、効いていない行がいつまでも表に残る。**
    def test_an_unused_alias_is_reported
      with_aliases([alias_entry('しまうまグルグル', 'そんな曲は無い')]) do |dir|
        warnings = import_with_warnings(dir, empty_db, 'alias')

        assert_equal(1, warnings.size)
        assert_equal('unused', warnings.first[:state])
        assert_equal([TrackImporter.normalize('そんな曲は無い')], warnings.first[:key])
      end
    end

    # ⚠ **全部当たっていれば黙る。**
    def test_a_used_alias_is_not_reported
      with_aliases([alias_entry('しまうまグルグル', 'テストのうた My True Love!')]) do |dir|
        assert_empty(import_with_warnings(dir, empty_db, 'alias'))
      end
    end

    # 🔴 **語りのトラックの表で、曲データに当たらない名前を残す**（#298）。
    # ⚠⚠ **書き間違いは「表に書いたのに効いていない」**ので、黙らせない。
    def test_an_unused_spoken_track_is_reported
      with_aliases([]) do |dir|
        spoken = [{'name' => 'しまうまグルグル'}, {'name' => 'そんなドラマは無い'}]
        File.write(File.join(dir, SpokenTracks::FILE), spoken.to_yaml)
        warnings = import_with_warnings(dir, empty_db, 'spoken')

        assert_equal(1, warnings.size)
        assert_equal('unused', warnings.first[:state])
        assert_equal(['そんなドラマは無い'], warnings.first[:name])
      end
    end

    # ⚠ **全部当たっていれば黙る。**
    def test_a_used_spoken_track_is_not_reported
      with_aliases([]) do |dir|
        File.write(File.join(dir, SpokenTracks::FILE), [{'name' => 'しまうまグルグル'}].to_yaml)

        assert_empty(import_with_warnings(dir, empty_db, 'spoken'))
      end
    end

    # 🔴 **MV の表で 1 行も当たらない名前を残す**（#498）。
    def test_an_unused_video_is_reported
      with_aliases([]) do |dir|
        videos = [
          {'name' => 'しまうまグルグル', 'url' => 'https://music.apple.com/jp/music-video/test/1'},
          {'name' => 'そんな曲は無い', 'url' => 'https://music.apple.com/jp/music-video/test/2'},
        ]
        File.write(File.join(dir, MusicVideos::FILE), videos.to_yaml)
        warnings = import_with_warnings(dir, empty_db, 'video')

        assert_equal(1, warnings.size)
        assert_equal('unused', warnings.first[:state])
        assert_equal(['そんな曲は無い'], warnings.first[:name])
      end
    end

    # 🔴 **壊れた MV の表も「何も取り込まずに落ちる」**（#317 と同じ線）。
    def test_a_broken_video_table_imports_nothing
      with_aliases([]) do |dir|
        File.write(File.join(dir, MusicVideos::FILE), [{'name' => 'しまうまグルグル', 'url' => 'https://example.test/'}].to_yaml)
        db = empty_db

        assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec}
        assert_equal(0, db[:track].count)
      end
    end

    # 🔴 **`seed/track_aliases.yaml` の 2 組が実際に寄ること**（#123 の実データ）。
    #
    # ⚠⚠ **`Setlist#version_key` はこのクラスメソッドを通る**ので、**ここが寄れば
    # 8 時間の並びでも 1 回になる。**⚠ **NFKC では寄らない**ことも併せて見る。
    def test_the_shipped_table_folds_the_known_variants
      [
        ['五匹の子ぶたとチャールストン', 'ごひきのこぶたとチャールストン'],
        ['南の島のハメハメハ大王', 'みなみのしまのハメハメハだいおう'],
      ].each do |kanji, kana|
        assert_not_equal(TrackImporter.normalize(kanji), TrackImporter.normalize(kana))
        assert_equal(TrackImporter.dedupe_key(kanji), TrackImporter.dedupe_key(kana))
      end
    end

    def test_missing_source
      assert_raise(Ginseng::NotFoundError) do
        TrackImporter.new(File.join(track_fixture_dir, 'nowhere'), db: empty_db).exec
      end
    end

    # ⚠ **訂正表だけを足した一時ディレクトリで見る。**共有のフィクスチャは触らない
    # （曲数を変えると他のテストの前提が動く）。
    def with_corrections(entries)
      Dir.mktmpdir do |dir|
        [TrackImporter::DAILY, TrackImporter::LIVE].each do |name|
          FileUtils.cp(File.join(track_fixture_dir, name), File.join(dir, name))
        end
        File.write(File.join(dir, TrackImporter::CORRECTIONS), entries.to_yaml)
        yield dir
      end
    end

    # ⚠ **分類の表だけを足した一時ディレクトリで見る**（#304・`with_corrections` と同じ形）。
    def with_kinds(entries)
      Dir.mktmpdir do |dir|
        [TrackImporter::DAILY, TrackImporter::LIVE].each do |name|
          FileUtils.cp(File.join(track_fixture_dir, name), File.join(dir, name))
        end
        File.write(File.join(dir, TrackImporter::KINDS), entries.to_yaml)
        yield dir
      end
    end

    def kind_entry(id, from, to)
      return {'id' => id, 'from' => from, 'to' => to, 'noticed' => Date.new(2026, 9, 11), 'reason' => 'テスト'}
    end

    # 🔴 **`kind` だけを正す**（#304）。⚠⚠ **曲名は変えない**（訂正表とは別物）。
    def test_kind_is_corrected
      with_kinds([kind_entry(1003, 'vocal', 'instrumental')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal('instrumental', db[:track][id: 1003][:kind])
        assert_equal('テストのうた My True Love!', db[:track][id: 1003][:name])
        assert_equal('vocal', db[:track][id: 1001][:kind])
      end
    end

    # ⚠ **`from` が一致しなければ正さず、消せる合図を残す**（訂正表の `fixed` / `unknown` と同じ）。
    def test_a_stale_kind_entry_is_reported
      with_kinds([kind_entry(1003, 'karaoke', 'vocal'), kind_entry(1001, 'bgm', 'instrumental')]) do |dir|
        db = empty_db
        warnings = import_with_warnings(dir, db, 'kind')

        assert_equal({1003 => 'fixed', 1001 => 'unknown'}, warnings.to_h {|w| [w[:id], w[:state]]})
        assert_equal('vocal', db[:track][id: 1003][:kind])
      end
    end

    # ⚠ 実際の cure-api を叩かない。`テスト歌手` だけを歌手として通す。
    FakeCureApi = Struct.new(:online) do
      def available?
        return online
      end

      def singer?(artist_name)
        return online && artist_name.to_s == 'テスト歌手'
      end
    end

    def soundtrack(online: true)
      return SoundtrackSong.new(cure_api: FakeCureApi.new(online))
    end

    # サントラ盤（`bgm`）に歌手名義の行を 2 本置く（フルサイズと映画サイズ）。
    def edit_soundtrack_songs(rows)
      full = rows.find {|row| row['trackId'] == 1005}
      full['artistName'] = 'テスト歌手'
      full['trackName'] = 'サントラのうた'
      short = rows.find {|row| row['trackId'] == 1006}
      short['artistName'] = 'テスト歌手'
      short['trackName'] = 'サントラのうた(映画サイズ)'
    end

    # 🔴 **サントラ盤の中の歌を `bgm` から外す**（#497）。⚠⚠ **作曲家の名義は劇伴のまま。**
    def test_songs_on_a_soundtrack_leave_bgm
      db, = import_edited_rows('soundtrack', soundtrack: soundtrack) {|rows| edit_soundtrack_songs(rows)}

      assert_equal('vocal', db[:track][id: 1005][:kind])
      assert_equal('tv_size', db[:track][id: 1006][:kind])
      assert_equal('instrumental', db[:track][id: 1009][:kind])
      assert_equal('karaoke', db[:track][id: 1011][:kind])
    end

    # ⚠⚠ **歌手の一覧が引けないと、歌手名義の行は `bgm` に残る。黙らない。**
    def test_an_unavailable_singer_list_is_reported
      db, warnings = import_edited_rows('soundtrack', soundtrack: soundtrack(online: false)) do |rows|
        edit_soundtrack_songs(rows)
      end

      assert_equal('bgm', db[:track][id: 1005][:kind])
      assert_equal(['cure-api is unavailable'], warnings.map {|w| w[:message]})
    end

    # ⚠⚠ **分類の表が先**（行ごとに名指しした判断のほうが強い）。
    def test_the_kind_table_wins_over_the_soundtrack_rule
      with_kinds([kind_entry(1005, 'bgm', 'instrumental')]) do |dir|
        rows = JSON.parse(File.read(File.join(dir, TrackImporter::DAILY)))
        edit_soundtrack_songs(rows)
        File.write(File.join(dir, TrackImporter::DAILY), JSON.generate(rows))
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack).exec

        assert_equal('instrumental', db[:track][id: 1005][:kind])
        assert_equal('tv_size', db[:track][id: 1006][:kind])
      end
    end

    # 🔴 **重みの無い `kind` へは正させない**（⚠⚠ **その曲が抽選で永久に出なくなる**）。
    def test_an_unweighted_kind_is_an_error
      with_kinds([kind_entry(1003, 'vocal', 'drama')]) do |dir|
        assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: empty_db, soundtrack: soundtrack_without_singers).exec}
      end
    end

    # 🔴 **壊れた表は 4 枚とも「何も取り込まずに落ちる」**（#317）。⚠⚠ **語りの表だけ確定の後に
    # 読んでいたので、曲データは入ったうえで落ちていた。**
    def test_a_broken_spoken_table_imports_nothing
      with_aliases([]) do |dir|
        File.write(File.join(dir, SpokenTracks::FILE), [{'name' => ''}].to_yaml)
        db = empty_db

        assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec}
        assert_equal(0, db[:track].count)
      end
    end

    # 🔴 **`id` を引用符で囲んだ行は弾く**（#317）。⚠⚠ **文字列になり、どの曲にも当たらないまま
    # 気づけなかった。**
    def test_a_quoted_id_is_an_error
      with_corrections([{'id' => '1003', 'from' => 'a', 'to' => 'b'}]) do |dir|
        db = empty_db

        error = assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec}
        assert_include(error.message, '引用符で囲まない')
        assert_equal(0, db[:track].count)
      end
      with_kinds([kind_entry('1003', 'vocal', 'instrumental')]) do |dir|
        assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: empty_db, soundtrack: soundtrack_without_singers).exec}
      end
    end

    # ⚠ **名義の訂正表だけを足した一時ディレクトリで見る**（#565・`with_corrections` と同じ形）。
    def with_artists(entries)
      Dir.mktmpdir do |dir|
        [TrackImporter::DAILY, TrackImporter::LIVE].each do |name|
          FileUtils.cp(File.join(track_fixture_dir, name), File.join(dir, name))
        end
        File.write(File.join(dir, TrackImporter::ARTISTS), entries.to_yaml)
        yield dir
      end
    end

    # 🔴 **供給元の名義の誤記を正す**（#565）。⚠ **曲名と同じく `from` が一致したときだけ** — 一致しなく
    # なったら正さずに警告を残す（その行はもう消せる）。⚠⚠ **表に無い行の名義は 1 文字も変わらない。**
    def test_artist_is_corrected
      with_artists([correction(1010, 'テスト歌手', '正しい歌手')]) do |dir|
        db = empty_db

        assert_empty(import_with_warnings(dir, db, 'artist'))
        assert_equal('正しい歌手', db[:track][id: 1010][:artist_name])
        assert_equal('テスト歌手', db[:track][id: 1003][:artist_name])
      end
      with_artists([correction(1010, '別の誤記', '正しい歌手')]) do |dir|
        db = empty_db
        warnings = import_with_warnings(dir, db, 'artist')

        assert_equal('テスト歌手', db[:track][id: 1010][:artist_name])
        assert_equal(['unknown'], warnings.map {|warning| warning[:state]})
      end
      with_artists([{'id' => '1010', 'from' => 'テスト歌手', 'to' => '正しい歌手'}]) do |dir|
        assert_raise(Ginseng::ValidateError) {TrackImporter.new(dir, db: empty_db, soundtrack: soundtrack_without_singers).exec}
      end
    end

    # 🔴 **配っている名義の訂正表の全行が、いまの普段用の曲データにそのまま当たること**（#565）。
    def test_the_shipped_artist_table_applies
      dir = File.join(Environment.dir, config['/track/dir'])
      rows = JSON.parse(File.read(File.join(dir, TrackImporter::DAILY)), symbolize_names: true)
        .to_h {|row| [row[:trackId], row]}
      entries = YAML.safe_load_file(File.join(dir, TrackImporter::ARTISTS),
        permitted_classes: [Date], symbolize_names: true)

      assert_false(entries.empty?)
      entries.each do |entry|
        assert_equal(entry[:from], rows.fetch(entry[:id])[:artistName], entry[:id])
      end
    end

    # 🔴 **曲データに無い `id` の行を残す**（#317）。⚠ **別名表・語りの表の `unused` と同じ合図。**
    def test_unused_correction_and_kind_entries_are_reported
      with_corrections([{'id' => 9999, 'from' => 'a', 'to' => 'b'}]) do |dir|
        warnings = import_with_warnings(dir, empty_db, 'correction')

        assert_equal([{track: 'correction', state: 'unused', id: [9999]}], warnings)
      end
      with_kinds([kind_entry(9999, 'vocal', 'instrumental'), kind_entry(1003, 'vocal', 'instrumental')]) do |dir|
        warnings = import_with_warnings(dir, empty_db, 'kind')

        assert_equal([{track: 'kind', state: 'unused', id: [9999]}], warnings)
      end
    end

    # 🔴 **当たらない行は画面にも出す**（#483 → `TrackCommand#import`）。⚠ **syslog と同じ中身を返す。**
    def test_unused_entries_are_returned_for_the_screen
      with_corrections([{'id' => 9999, 'from' => 'a', 'to' => 'b'}]) do |dir|
        importer = TrackImporter.new(dir, db: empty_db, soundtrack: soundtrack_without_singers)

        assert_empty(importer.unused)
        importer.exec

        assert_equal({correction: [9999]}, importer.unused)
      end
    end

    # 🔴 **配っている表の全行が、いまの普段用の曲データにそのまま当たること**
    # （⚠ **当たらない行は「表に書いたのに効いていない」**）。
    def test_the_shipped_kind_table_applies
      dir = File.join(Environment.dir, config['/track/dir'])
      rows = JSON.parse(File.read(File.join(dir, TrackImporter::DAILY)), symbolize_names: true)
        .to_h {|row| [row[:trackId], row]}
      entries = YAML.safe_load_file(File.join(dir, TrackImporter::KINDS),
        permitted_classes: [Date], symbolize_names: true)

      assert_false(entries.empty?)
      entries.each do |entry|
        assert_equal(entry[:from], rows.fetch(entry[:id])[:kind], entry[:id])
      end
    end

    def correction(id, from, to)
      return {'id' => id, 'from' => from, 'to' => to, 'noticed' => Date.new(2026, 8, 14), 'reason' => 'テスト'}
    end

    # ⚠ 取り込み中の警告を拾う。**訂正表を片付ける合図が実際に出ること**を見る。
    def import_with_warnings(dir, db, kind = 'correction', soundtrack: nil)
      importer = TrackImporter.new(dir, db: db, soundtrack: soundtrack || soundtrack_without_singers)
      warnings = []
      logger = Object.new
      logger.define_singleton_method(:warn) {|message| warnings.push(message)}
      logger.define_singleton_method(:info) {|message| message}
      importer.instance_variable_set(:@logger, logger)
      importer.exec
      return warnings.select {|message| message[:track] == kind}
    end

    # 普段用の行を書き換えてから取り込む（#283）。⚠ **戻り値は `[db, その種類の警告]`。**
    def import_edited_rows(kind, soundtrack: nil)
      Dir.mktmpdir do |dir|
        FileUtils.cp(File.join(track_fixture_dir, TrackImporter::LIVE), File.join(dir, TrackImporter::LIVE))
        rows = JSON.parse(File.read(File.join(track_fixture_dir, TrackImporter::DAILY)))
        yield rows
        File.write(File.join(dir, TrackImporter::DAILY), JSON.generate(rows))
        db = empty_db
        return [db, import_with_warnings(dir, db, kind, soundtrack: soundtrack)]
      end
    end

    # 🔴 **許可したホストの https でなければ `url` を空にする**（#283）。⚠⚠ **行は消さない**
    # （`linkable` から外れるので曲紹介にもライブにも出ない）。⚠ **落とした行は警告に残す。**
    def test_an_unexpected_url_host_is_dropped
      db, warnings = import_edited_rows('url') do |rows|
        rows.find {|row| row['trackId'] == 1001}['trackViewUrl'] = 'https://evil.example/track/1001'
        rows.find {|row| row['trackId'] == 1002}['trackViewUrl'] = 'http://music.apple.com/track/1002'
      end

      assert_nil(db[:track][id: 1001][:url])
      assert_nil(db[:track][id: 1002][:url])
      assert_equal('しまうまグルグル', db[:track][id: 1001][:name])
      assert_equal([1001, 1002], warnings.first[:id])
      assert_not_include(TrackRepository.new(db).linkable.select_map(:id), 1001)
    end

    # 🔴 **取り込み元に無い行の URL も見る**（Codex の P2）。⚠⚠ **取り込みは行を消さないので、
    # 以前入った行の URL が検査を通らないまま残っていた。**
    def test_a_retained_row_with_an_unexpected_url_is_dropped
      db = empty_db
      TrackImporter.new(track_fixture_dir, db: db, soundtrack: soundtrack_without_singers).exec
      row = db[:track][id: 1001].merge(id: 424_242, url: 'https://evil.example/track/424242')
      db[:track].insert(row)
      warnings = import_with_warnings(track_fixture_dir, db, 'url')

      assert_nil(db[:track][id: 424_242][:url])
      assert_equal([424_242], warnings.first[:id])
    end

    # ⚠ **許可したホストだけなら黙る**（フィクスチャは `music.apple.com`）。
    def test_allowed_urls_are_quiet
      _, warnings = import_edited_rows('url') {|_rows| nil}

      assert_empty(warnings)
    end

    # 🔴 **メンションになる形は残す**（#283）。⚠ **落とさない**（投稿の側で上流の `escape_sigils` が崩す）。
    # ⚠⚠ **直前が語中文字なら当たらない**（`H@ppy Together!!!`）。
    def test_a_mention_shaped_name_is_reported
      db, warnings = import_edited_rows('mention') do |rows|
        rows.find {|row| row['trackId'] == 1001}['trackName'] = 'ありがとう @makoto'
        rows.find {|row| row['trackId'] == 1002}['trackName'] = 'H@ppy Together!!!'
      end

      assert_equal([1001], warnings.first[:id])
      assert_equal('ありがとう @makoto', db[:track][id: 1001][:name])
    end

    # ⚠⚠ **供給元が間違えた曲名を訂正する**（#58）。⚠ **鍵は訂正後の曲名から作る** —
    # 訂正前で作ると重複がたたまれず、ライブの並びで同じ曲が隣接したままになる。
    def test_correction_fixes_the_name_and_the_dedupe_key
      with_corrections([correction(1010, '日付が壊れている曲', 'テスト組曲')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal('テスト組曲', db[:track][id: 1010][:name])
        assert_equal(db[:track][id: 1009][:dedupe_key], db[:track][id: 1010][:dedupe_key])
      end
    end

    # ⚠⚠ **訂正表に無い曲名は 1 文字も変わらない。**これが無いと、訂正表が
    # 「表記ゆれを一般に吸収する規則」に育ってしまう（別の曲を潰す）。
    def test_untouched_names_are_identical
      with_corrections([correction(1010, '日付が壊れている曲', 'テスト組曲')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec
        expected = track_db[:track].exclude(id: 1010).order(:id).select_map([:id, :name, :dedupe_key])

        assert_equal(expected, db[:track].exclude(id: 1010).order(:id).select_map([:id, :name, :dedupe_key]))
      end
    end

    # ⚠⚠ **`from` が一致しなければ訂正しない。**⚠ 訂正表そのものを見直す合図として
    # 警告を残す。
    def test_correction_is_skipped_when_the_source_changed
      with_corrections([correction(1010, 'もう存在しない曲名', 'テスト組曲')]) do |dir|
        db = empty_db
        warnings = import_with_warnings(dir, db)

        assert_equal('日付が壊れている曲', db[:track][id: 1010][:name])
        assert_equal(1, warnings.size)
        assert_equal('unknown', warnings.first[:state])
      end
    end

    # ⚠⚠ **供給元が直した形（曲名が `to` と一致）でも黙らない**（#72 のレビュー指摘）。
    # ⚠ **上流が直すときの一番ありふれた形がこれ**で、素通しにすると
    # **「この行はもう消せる」という合図が永久に出ない。**
    def test_an_upstream_fix_is_reported_as_obsolete
      with_corrections([correction(1010, 'もう存在しない曲名', '日付が壊れている曲')]) do |dir|
        db = empty_db
        warnings = import_with_warnings(dir, db)

        # ⚠ 曲名は供給元のまま（訂正はしない）。
        assert_equal('日付が壊れている曲', db[:track][id: 1010][:name])
        assert_equal(1, warnings.size)
        assert_equal('fixed', warnings.first[:state])
        assert_equal(1010, warnings.first[:id])
      end
    end

    # ⚠ 訂正が当たっている間は警告を出さない（片付けの合図と混ざらない）。
    def test_an_applied_correction_is_quiet
      with_corrections([correction(1010, '日付が壊れている曲', 'テスト組曲')]) do |dir|
        assert_empty(import_with_warnings(dir, empty_db))
      end
    end

    # ⚠ `makoto track import` を流し直しても訂正が戻らないこと。
    def test_correction_survives_a_reimport
      with_corrections([correction(1010, '日付が壊れている曲', 'テスト組曲')]) do |dir|
        db = empty_db
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec
        TrackImporter.new(dir, db: db, soundtrack: soundtrack_without_singers).exec

        assert_equal('テスト組曲', db[:track][id: 1010][:name])
      end
    end

    # ⚠ 訂正表は無くてもよい（あとから足せる）。
    def test_import_without_a_corrections_file
      assert_false(File.exist?(File.join(track_fixture_dir, TrackImporter::CORRECTIONS)))
      assert_equal(12, TrackImporter.new(track_fixture_dir, db: empty_db, soundtrack: soundtrack_without_singers).exec[:track])
    end

    # ⚠⚠ 名義違い・盤違いの同一曲が同じ鍵になること。duration は 1〜3 秒ばらつくので
    # 鍵に使えない（実データで確認済み）。
    def test_dedupe_key_merges_duplicates
      db = track_db

      assert_equal(db[:track][id: 1001][:dedupe_key], db[:track][id: 1002][:dedupe_key])
    end

    # ⚠ 全角・空白・記号の揺れを NFKC で吸収すること。実データでも
    # 「プリキュア! カナYell☆ミラクル」と「プリキュア！カナYell☆ミラクル」が出てくる。
    def test_dedupe_key_normalizes_width_and_symbols
      assert_equal(
        TrackImporter.dedupe_key('テストのうた My True Love!'),
        TrackImporter.dedupe_key('テストのうた　Ｍｙ　Ｔｒｕｅ　Ｌｏｖｅ！'),
      )
    end

    # ⚠⚠ **`♯`（U+266F・嬰記号）は約物ではないので `[[:punct:]]` で落ちない**（#74）。
    # ⚠ **`#`（U+0023）は約物なので落ちる。**片方だけ落ちると、
    # **`#キボウレインボウ#` と `♯キボウレインボウ♯` が別の曲になる。**
    # ⚠ **NFKC でも寄らない**（U+266F に互換分解が無い）ので、明示して落とす。
    def test_dedupe_key_absorbs_the_music_sharp_sign
      assert_equal(
        TrackImporter.dedupe_key('#キボウレインボウ#'),
        TrackImporter.dedupe_key('♯キボウレインボウ♯'),
      )
    end

    # ⚠ `♭` `♮` も同じ仲間として揃える（実データには 0 件だが、`♪` と同じ扱い）。
    def test_dedupe_key_absorbs_the_other_music_signs
      assert_equal('a', TrackImporter.dedupe_key('A♭'))
      assert_equal('a', TrackImporter.dedupe_key('A♮'))
      assert_equal('a', TrackImporter.dedupe_key('A♪'))
    end

    def test_dedupe_key_keeps_different_songs_apart
      assert_not_equal(
        TrackImporter.dedupe_key('しまうまグルグル'),
        TrackImporter.dedupe_key('しまうまグルグル (オリジナル・カラオケ)'),
      )
    end
  end
end
