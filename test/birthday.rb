module Makoto
  # 誕生日のお祝い（#31）。⚠ cure-api は引かない（`girls:` で行を渡す）。
  class BirthdayTest < TestCase
    GIRLS = [
      {girl_name: 'cure_black', precure_name: 'キュアブラック', human_name: '美墨 なぎさ',
       cast_name: '本名 陽子', birthday: '10/10', cast_birthday: '1/7'},
      # 同じ人の 2 つの姿。誕生日は本来の姿の行にだけ載る（#31 の 2026-09-05）。
      {girl_name: 'cure_bloom', precure_name: 'キュアブルーム', human_name: '日向 咲',
       cast_name: '樹元 オリエ', birthday: '8/7', cast_birthday: '12/3'},
      {girl_name: 'cure_bright', precure_name: 'キュアブライト', human_name: '日向 咲',
       cast_name: '樹元 オリエ', birthday: nil, cast_birthday: '12/3'},
      # 演じた役に誕生日が無い声優。
      {girl_name: 'shiny_luminous', precure_name: 'シャイニールミナス', human_name: '九条 ひかり',
       cast_name: '田中 理恵', birthday: nil, cast_birthday: '1/3'},
      # ドキドキの仲間（人で当てる）と、同じ日の声優。
      {girl_name: 'cure_rosetta', precure_name: 'キュアロゼッタ', human_name: '四葉 ありす',
       cast_name: '渕上 舞', birthday: '5/28', cast_birthday: '5/28'},
      {girl_name: 'cure_ace', precure_name: 'キュアエース', human_name: '円 亜久里',
       cast_name: '釘宮 理恵', birthday: nil, cast_birthday: '5/30'},
      {girl_name: 'cure_sword', precure_name: 'キュアソード', human_name: '剣崎 真琴',
       cast_name: '宮本 佳那子', birthday: '11/4', cast_birthday: '11/4'},
    ].map {|girl| girl.transform_keys(&:to_s)}.freeze

    def setup
      super
      @repository = MessageRepository.new(corpus_db)
      @fetches = 0
      add('birthday-precure-01', 'birthday_precure', '{precure_name}、誕生日おめでとう。')
      add('birthday-cast-01', 'birthday_cast', '{cast_name}さん、おめでとうございます。{precure_name}を演じている方。')
      add('birthday-cast-only-01', 'birthday_cast_only', '{precure_name}の誕生日は、私も知らないんです。')
      FileUtils.rm_f(Heartbeat.path)
    end

    def teardown
      FileUtils.rm_f(Heartbeat.path)
      super
    end

    def skipped
      return Heartbeat.skipped_posts(within: 60)[Birthday::NAME]
    end

    def add(slug, type, body, **date)
      return @repository.upsert(slug: slug, type: type, body: body, **date)
    end

    def birthday(girls = GIRLS)
      return Birthday.new(repository: @repository, girls: lambda {
        @fetches += 1
        raise Ginseng::GatewayError, 'down' if girls.nil?
        girls
      })
    end

    def jst(month, day, hour = 9, minute = 0, year: 2026)
      return Time.new(year, month, day, hour, minute, 0, '+09:00')
    end

    def kinds(date, girls = GIRLS)
      return birthday(girls).source.targets(date).map {|target| [target[:kind], target[:girl]['girl_name']]}
    end

    # 09:00 から 1 分おきに 5 枠（1 件 1 投稿）。⚠ 日曜の実況の窓（〜09:00）の外。
    def test_timetable
      times = birthday.timetable.times(Date.new(2026, 12, 3))

      assert_equal(5, times.size)
      assert_equal(jst(12, 3), times.first)
      assert_equal(jst(12, 3, 9, 4), times.last)
      assert_equal('birthday-20261203T000000Z', birthday.job.idempotency_key(jst(12, 3)))
    end

    # 🔴 **誕生日が空の別の姿は「誕生日が無い」と読まない**。声優は 1 人 1 回。
    def test_targets_join_the_forms_of_one_person
      assert_equal([['cast', 'cure_bloom']], kinds(Date.new(2026, 12, 3)))
      assert_equal([['precure', 'cure_bloom']], kinds(Date.new(2026, 8, 7)))
      assert_equal([['cast_only', 'shiny_luminous']], kinds(Date.new(2026, 1, 3)))
      assert_equal([['precure', 'cure_rosetta'], ['cast', 'cure_rosetta']], kinds(Date.new(2026, 5, 28)))
      assert_equal([], kinds(Date.new(2026, 12, 4)))
    end

    # 🔴 **11/4 は出さない**（ライブの台本が持つ）。
    def test_skips_the_live_day
      assert_equal([], kinds(Date.new(2026, 11, 4)))
      assert_nil(birthday.source.call(jst(11, 4)))
    end

    # 枠の n 番目が n 人目。タグはコードが付け、名前の空白を詰める。
    def test_posts_one_person_per_slot
      add('birthday-friend-0528', 'birthday_friend', 'ありす、誕生日おめでとう。', month: 5, day: 28)
      source = birthday.source

      assert_equal("ありす、誕生日おめでとう。\n#生誕祭 #キュアロゼッタ生誕祭 #キュアロゼッタ生誕祭2026",
        source.call(jst(5, 28)))
      assert_equal("渕上舞さん、おめでとうございます。キュアロゼッタを演じている方。\n" \
        '#生誕祭 #渕上舞生誕祭 #渕上舞生誕祭2026', source.call(jst(5, 28, 9, 1)))
      assert_nil(source.call(jst(5, 28, 9, 2)))
      assert_equal("キュアブラック、誕生日おめでとう。\n#生誕祭 #キュアブラック生誕祭 #キュアブラック生誕祭2026",
        source.call(jst(10, 10)))
      assert_match(/\Aシャイニールミナスの誕生日は、私も知らないんです。\n#生誕祭 #田中理恵生誕祭/,
        source.call(jst(1, 3)))
    end

    # 🔴 **人で当てる原稿が型に勝つ**。仲間は `YYYY-MM-DD` が `MM-DD` に勝つ。
    def test_people_scripts_win
      add('birthday-friend-0528', 'birthday_friend', 'ありす、誕生日おめでとう。', month: 5, day: 28)
      add('birthday-friend-0528-2027', 'birthday_friend', 'ありす、今年は花を。', month: 5, day: 28, year: 2027)
      add('birthday-ace', 'birthday_ace', '今日は釘宮理恵さんのお誕生日です。')

      assert_match(/\Aありす、誕生日おめでとう。\n#生誕祭 #キュアロゼッタ生誕祭/, birthday.source.call(jst(5, 28)))
      assert_match(/\Aありす、今年は花を。/, birthday.source.call(jst(5, 28, year: 2027)))
      assert_match(/\A今日は釘宮理恵さんのお誕生日です。\n#生誕祭 #釘宮理恵生誕祭/, birthday.source.call(jst(5, 30)))
    end

    # 🔴 **人で当てる原稿が無ければ、型に戻さず見送る**（釘宮さんに「役の誕生日を知らない」と言わない）。
    def test_people_without_scripts_are_skipped
      assert_nil(birthday.source.call(jst(5, 30)))
    end

    # 🔴 **cure-api が引けなければ見送る**（例外を上げない）。見送ったことは `makoto status` に残す
    # （v1.4.0 のリリース前レビューの黄 1）。
    def test_skips_when_girls_are_unavailable
      assert_nil(birthday(nil).source.call(jst(5, 28)))
      assert_equal('girls unavailable', skipped[:reason])
    end

    # 🔴 **原稿が無くて見送ったことも残す**（人で当てる原稿の入れ忘れ）。
    def test_a_missing_script_is_recorded
      assert_nil(birthday.source.call(jst(5, 30)))
      assert_equal('no script for birthday_ace', skipped[:reason])
    end

    # 対象の無い枠は見送りではない（何も残さない）。
    def test_an_empty_slot_is_not_a_skip
      assert_nil(birthday.source.call(jst(12, 4)))
      assert_nil(skipped)
    end

    # 🔴 **空の一覧・`M/D` の誕生日が無い一覧は「引けない」**（毎日 0 件で黙らない）。
    def test_an_empty_or_malformed_list_is_unavailable
      assert_false(birthday([]).source.girls_available?)
      malformed = GIRLS.map {|girl| girl.merge('birthday' => girl['birthday'] && "2026-#{girl['birthday']}")}

      assert_false(birthday(malformed).source.girls_available?)
      assert_true(birthday.source.girls_available?)
      # ⚠ 下見の確かめは痕跡を書かない。
      assert_nil(skipped)
    end

    # 🔴 **cure-api の待ちは短く、繰り返さない**（v1.4.0 のリリース前レビューの黄 2）。
    def test_the_fetch_waits_briefly
      http = Birthday.new.send(:http)

      assert_equal(Birthday::FETCH_TIMEOUT, http.timeout)
      assert_equal(0, http.retry_limit)
    end

    # 枠の外では引きに行かない。
    def test_outside_slots
      source = birthday.source

      assert_nil(source.call(jst(5, 28, 10)))
      assert_equal(0, @fetches)
    end
  end
end
