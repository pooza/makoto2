module Makoto
  # 誕生日のお祝いの下見（#31・v1.4.0 のリリース前レビューの黄 4 / 黄 5）。⚠ cure-api は引かない。
  class BirthdayCommandTest < TestCase
    def setup
      super
      @repository = MessageRepository.new(corpus_db)
      @repository.upsert(slug: 'birthday-precure-01', type: 'birthday_precure', body: '{precure_name}、誕生日おめでとう。')
    end

    def birthday(girls)
      return Birthday.new(repository: @repository, girls: lambda {
        raise Ginseng::GatewayError, 'down' if girls.nil?
        girls
      })
    end

    def command(girls: BirthdayTest::GIRLS, **options)
      subject = BirthdayCommand.new
      subject.options = {days: BirthdayCommand::DEFAULT_DAYS}.merge(options)
      subject.instance_variable_set(:@birthday, birthday(girls))
      return subject
    end

    # 標準出力と標準エラーと、`exit` したらその状態を返す。
    def run_preview(subject)
      out = $stdout
      err = $stderr
      $stdout = StringIO.new
      $stderr = StringIO.new
      status = nil
      begin
        subject.preview
      rescue SystemExit => e
        status = e.status
      end
      return $stdout.string, $stderr.string, status
    ensure
      $stdout = out
      $stderr = err
    end

    # 日付を渡した日から、1 日ぶんずつ出る。
    def test_preview_prints_a_day_each
      output, _, status = run_preview(command(date: '2026-10-09', days: 3))

      assert_nil(status)
      assert_equal(['2026-10-09: 0 件', '2026-10-10: 1 件', '2026-10-11: 0 件'], output.lines.map(&:chomp).grep(/\A\d{4}-/))
      assert_include(output, 'キュアブラック、誕生日おめでとう。')
    end

    # ⚠ 原稿が無い人は「見送り」と書く。
    def test_preview_marks_a_missing_script
      output, = run_preview(command(date: '2026-05-30', days: 1))

      assert_include(output, '⚠ 原稿がありません（見送り）')
    end

    # 🔴 **cure-api が引けなければ、0 件を並べずに終了コード 1**（黄 4）。
    def test_preview_stops_when_girls_are_unavailable
      output, error, status = run_preview(command(girls: nil, date: '2026-10-10'))

      assert_equal(1, status)
      assert_equal('', output)
      assert_include(error, '/girls')
    end

    def test_preview_rejects_bad_options
      _, error, status = run_preview(command(date: '2026-10-10', days: 0))

      assert_equal(1, status)
      assert_include(error, '日数は 1 以上')
      _, error, status = run_preview(command(date: 'not-a-date'))

      assert_equal(1, status)
      assert_include(error, '日付が読めません')
    end
  end
end
