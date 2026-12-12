module Makoto
  # 誕生日のお祝い（#31）。旧 MAKOTO の仕事を戻したもの。
  #
  # | 枠 | 時刻 | 中身 |
  # | --- | --- | --- |
  # | `birthday` | 09:00〜09:04（1 分おき） | その日が誕生日のプリキュア・声優を 1 人ずつ（→ `BirthdaySource`） |
  #
  # 🔴 **対象は cure-api の `/girls` から毎日引く**（MAKOTO に誕生日を抱え込まない）。
  # ⚠ **増子（@mikabot）の「予定」の告知は残す**（3 日前から当日まで・00:15）。MAKOTO はお祝いだけを出す
  # （2026-12-09 オーナー）。
  # ⚠ **1 件 1 投稿。**枠の n 番目が、その日の n 人目を祝う。対象の無い枠は何も出さない。
  class Birthday
    include Package

    PREFIX = '/birthday'.freeze

    # ⚠ **冪等キーの前半になるので動かさない**（`birthday-{枠の時刻 UTC}`）。
    NAME = 'birthday'.freeze

    KINDS = ['precure', 'cast', 'cast_only'].freeze

    # cure-api の `/girls` を待つ秒数（→ `http`）。
    FETCH_TIMEOUT = 10

    # @param repository [MessageRepository] テストが差し替えるためだけの口
    # @param girls [#call] cure-api の `/girls` の行を返すもの。テストが差し替えるためだけの口
    def initialize(repository: nil, girls: nil)
      @repository = repository
      @girls = girls
    end

    # 対象の種類 → 原稿の type。
    def types
      return KINDS.to_h {|kind| [kind, config["#{PREFIX}/types/#{kind}"].to_s]}
    end

    # 人で当てる原稿（対象の種類 → girl_name → type）。⚠ `cast_only` は `cast` の表を見る。
    # ⚠ 設定は平たいキー（`/birthday/people/precure/cure_heart`）なので、名前は `keys` で集める。
    def people
      return ['precure', 'cast'].to_h do |kind|
        prefix = "#{PREFIX}/people/#{kind}"
        [kind, config.keys(prefix).to_h {|name| [name, config["#{prefix}/#{name}"].to_s]}]
      end
    end

    # 祝わない日（`MM-DD`）。
    def skip_dates
      return Array(optional_config("#{PREFIX}/skip_dates", [])).map(&:to_s)
    end

    def timetable
      @timetable ||= Timetable.new(
        start: config["#{PREFIX}/timetable/start"],
        finish: config["#{PREFIX}/timetable/finish"],
        interval: config["#{PREFIX}/timetable/interval"],
      )
      return @timetable
    end

    def source
      @source ||= BirthdaySource.new(
        repository: @repository || MessageRepository.new,
        girls: @girls || method(:fetch_girls),
        timetable: timetable,
        rules: {types: types, people: people, skip_dates: skip_dates},
      )
      return @source
    end

    def job
      validate
      return PostingJob.new(name: NAME, timetable: timetable, source: source)
    end

    private

    def validate
      types.each do |kind, type|
        raise Ginseng::ConfigError, "birthday: /types/#{kind} is missing" if type.empty?
      end
      return nil
    end

    def fetch_girls
      url = config['/cure_api/url'].to_s
      raise Ginseng::ConfigError, '/cure_api/url is missing' if url.empty?
      records = http.get("#{url}/girls").parsed_response
      return records if records.is_a?(Array) && records.all?(Hash)
      raise Ginseng::GatewayError, 'cure-api: unexpected /girls'
    end

    # 🔴 **待ちを短くする**（v1.4.0 のリリース前レビューの黄 2）。既定（30 秒 × 3 回）のままだと
    # 1 回の取得で約 92 秒かかりうる。tick はジョブを順に回すので、後ろの枠（拾う幅 30 秒）を取りこぼす。
    # ⚠ 次の枠がまた引きに行くので、ここでは繰り返さない。
    def http
      http = HTTP.new
      http.timeout = FETCH_TIMEOUT
      http.retry_limit = 0
      return http
    end
  end
end
