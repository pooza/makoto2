module Makoto
  class TrackPresenterTest < TestCase
    def track(**options)
      return {
        name: '〜SONGBIRD〜',
        artist_name: 'キュアソード/剣崎真琴(CV:宮本佳那子)',
        collection_name: 'テストアルバム A',
        url: 'https://example.test/track/1',
      }.merge(options)
    end

    # ⚠⚠ **画像を添付しない。URL を貼って SNS のプレビューカードに任せる**
    # （→ docs/design.md「画像添付は実装しない」）。本文に出るのは曲名・名義・URL の 3 行だけ。
    def test_song_has_three_lines
      expected = "♪ 〜SONGBIRD〜\nキュアソード/剣崎真琴(CV:宮本佳那子)\nhttps://example.test/track/1"

      assert_equal(expected, TrackPresenter.new(track).to_s)
    end

    # ⚠ カバーは断りを添える。⚠ ゲストコーナーであることが本文だけで分かること。
    def test_cover_carries_the_prefix
      text = TrackPresenter.new(track, prefix: '（お借りした歌）').to_s

      assert_equal('（お借りした歌）', text.lines.first.chomp)
      assert_includes(text, '♪ 〜SONGBIRD〜')
    end

    # 🔴 **供給元の曲名が意図しないタグを作らない**（→ `MastodonService.escape_sigils`・2026-09-08・#524）。
    # ⚠⚠ **実データは `#キボウレインボウ#` の 7 行**で、⚠ **`♪ ` の後ろなので
    # `#` の直前が空白になり、投稿先の `HASHTAG_RE` に当たる。**
    def test_a_title_starting_with_a_hash_does_not_become_a_tag
      text = TrackPresenter.new(track(name: '#キボウレインボウ#')).to_s

      assert_includes(text, '♪ # キボウレインボウ#')
    end

    # 🔴 **アルバム名と名義は行頭に来る**ので、**そちらの `#` も当たる。**
    # ⚠⚠ **欄ごとではなく組み上げた本文に当てている理由。**
    def test_a_credit_starting_with_a_hash_does_not_become_a_tag
      text = TrackPresenter.new(track(artist_name: '#テスト名義')).to_s

      assert_includes(text, "\n# テスト名義")
    end

    # 🔴 **ASCII-8BIT の曲名でも本文が組める**（#280）。
    #
    # ⚠⚠ **`Sequel` / SQLite は非 ASCII を ASCII-8BIT で返しうる**（#124 / #79）。
    # ⚠ **落ちるのは連結ではなく `TrackName.normalize_marks` の正規表現**（実測）で、
    # 🔴 **受けるのは `PostingJob#create_text` の `rescue`** ＝ **その枠は 1 文字も
    # 投稿されない**（#192 が `HashtagSource` だけを塞いだ形）。
    def test_a_binary_title_still_makes_a_body
      name = '〜SONGBIRD〜'.dup.force_encoding(Encoding::ASCII_8BIT)
      text = TrackPresenter.new(track(name: name)).to_s

      assert_equal('♪ 〜SONGBIRD〜', text.lines.first.chomp)
      assert_equal(Encoding::UTF_8, text.encoding)
    end

    # ⚠ **名義・アルバム名・URL も同じ**（🔴 **どの欄から来ても連結は同じ形で落ちる**）。
    def test_a_binary_credit_and_collection_still_make_a_body
      text = TrackPresenter.new(
        track(
          artist_name: 'キュアソード/剣崎真琴(CV:宮本佳那子)'.dup.force_encoding(Encoding::ASCII_8BIT),
          collection_name: 'テストアルバム A'.dup.force_encoding(Encoding::ASCII_8BIT),
        ),
        collection: true,
      ).to_s

      assert_include(text, 'テストアルバム A')
      assert_include(text, 'キュアソード/剣崎真琴(CV:宮本佳那子)')
    end

    # 🔴 **前置きも同じ**（#280）— ⚠⚠ **曲紹介の前置きは `message` の 1 行**なので、
    # **曲名と同じ経路で ASCII-8BIT が来る**（#293 → `SongSource#prefix_record`）。
    def test_a_binary_prefix_still_makes_a_body
      prefix = '（お借りした歌）'.dup.force_encoding(Encoding::ASCII_8BIT)
      text = TrackPresenter.new(track, prefix: prefix).to_s

      assert_equal('（お借りした歌）', text.lines.first.chomp)
      assert_include(text, '♪ 〜SONGBIRD〜')
    end

    # ⚠ **Shift_JIS は中身を保ったまま寄せる**（🔴 **`encode` であって貼り替えでは
    # ない** → `Text`）。⚠⚠ **貼り替えると `凜々` が `ꣁX` になる。**
    def test_a_shift_jis_title_keeps_its_characters
      text = TrackPresenter.new(track(name: '凜々'.encode('Windows-31J'))).to_s

      assert_equal('♪ 凜々', text.lines.first.chomp)
    end

    # ⚠ **語中の `@` は無傷**（実データの `H@ppy Together!!!` 系 12 行）。
    # 🔴 **上流の `escape_status` を使わなかったのはこれを壊さないため。**
    def test_an_at_sign_inside_a_title_is_left_alone
      text = TrackPresenter.new(track(name: 'H@ppy Together!!!')).to_s

      assert_includes(text, '♪ H@ppy Together!!!')
    end

    # ⚠ 空行を作らない。url が無い曲は母集合から外れているが、ここでも詰める。
    def test_missing_field_does_not_leave_a_blank_line
      text = TrackPresenter.new(track(url: nil)).to_s

      assert_equal(2, text.lines.size)
      assert_not_includes(text, "\n\n")
    end

    # ⚠ **ライブは曲名の括弧書きを落とす**（#119）。⚠⚠ **落とすかどうかは呼ぶ側が決める** —
    # **日常の曲紹介（#16）では落とさない**（オーナー判断・2026-08-19）。
    def test_plain_name_drops_brackets
      text = TrackPresenter.new(track(name: 'パジャマジャ(光るパジャマCM曲)'), plain_name: true).to_s

      assert_includes(text, '♪ パジャマジャ')
      assert_not_includes(text, '光るパジャマ')
    end

    def test_brackets_survive_by_default
      text = TrackPresenter.new(track(name: 'パジャマジャ(光るパジャマCM曲)')).to_s

      assert_includes(text, '♪ パジャマジャ(光るパジャマCM曲)')
    end

    # ⚠⚠ **感嘆符・疑問符は常に揃える**（#120）。⚠ **こちらはライブ限定ではない。**
    def test_marks_are_normalized_in_both_modes
      assert_includes(TrackPresenter.new(track(name: 'スマイル!')).to_s, '♪ スマイル！')
      assert_includes(
        TrackPresenter.new(track(name: 'いえイェイ!!'), plain_name: true).to_s,
        '♪ いえイェイ!!',
      )
    end

    # 🔴 **名義を出さない形**（#121）。⚠ **行ごと落とす**（空行を作らない）。
    def test_the_credit_can_be_hidden
      text = TrackPresenter.new(track, artist: false).to_s

      assert_equal(2, text.lines.size)
      assert_not_includes(text, 'キュアソード')
      assert_not_includes(text, "\n\n")
    end

    def test_the_credit_is_shown_by_default
      assert_equal('キュアソード/剣崎真琴(CV:宮本佳那子)', TrackPresenter.new(track).credit)
      assert_nil(TrackPresenter.new(track, artist: false).credit)
    end

    # ⚠⚠ **断りの後ろは 1 行アキ**（#122）。⚠ **断りと曲名が地続きだと、断りが曲名の
    # 一部に見える。**
    def test_the_prefix_is_followed_by_a_blank_line
      text = TrackPresenter.new(track, prefix: '（お借りした歌）').to_s

      assert_equal(['（お借りした歌）', '', '♪ 〜SONGBIRD〜'],
        text.lines.first(3).map(&:chomp))
    end

    # ⚠ 断りが無いとき（本編の曲）に先頭が空行にならないこと。
    def test_without_a_prefix_there_is_no_blank_line
      assert_not_includes(TrackPresenter.new(track).to_s, "\n\n")
    end

    def test_blank_prefix_is_ignored
      assert_equal(TrackPresenter.new(track).to_s, TrackPresenter.new(track, prefix: '').to_s)
    end

    # 🔴 **劇伴はアルバム／シリーズを主役にする**（#16）。⚠⚠ **`bgm` の名義は作曲家**
    # なので、⚠ **どのシリーズの曲かはアルバム名にしか書いていない。**
    # ⚠ **出すかどうかは呼ぶ側が決める**（ライブは出さない → 冒頭の表）。
    def test_the_album_is_placed_before_the_credit
      text = TrackPresenter.new(track, collection: true).to_s

      assert_equal(['♪ 〜SONGBIRD〜', 'テストアルバム A', 'キュアソード/剣崎真琴(CV:宮本佳那子)',
        'https://example.test/track/1'], text.lines.map(&:chomp))
    end

    def test_the_album_is_hidden_by_default
      assert_not_include(TrackPresenter.new(track).to_s, 'テストアルバム A')
      assert_nil(TrackPresenter.new(track).collection)
      assert_equal('テストアルバム A', TrackPresenter.new(track, collection: true).collection)
    end

    # ⚠⚠ **列は NULL 可。**🔴 **空でも行を作らない**（空行が挟まると本文が崩れる）。
    def test_a_missing_album_does_not_leave_a_blank_line
      text = TrackPresenter.new(track(collection_name: nil), collection: true).to_s

      assert_equal(3, text.lines.size)
      assert_not_include(text, "\n\n")
    end
  end
end
