module Makoto
  # 誕生日のお祝いの本文（#31 → `Birthday`）。枠の n 番目が、その日の n 人目を祝う。
  #
  # 🔴 **対象は 3 種類**（cure-api の `/girls` の 1 行から）:
  #
  # | 種類 | 当たる行 | 例 |
  # | --- | --- | --- |
  # | `precure` | `birthday` がその日 | キュアブラック（10/10） |
  # | `cast` | `cast_birthday` がその日で、演じた役に誕生日がある | 本名陽子さん（1/7） |
  # | `cast_only` | `cast_birthday` がその日で、演じた役に誕生日が無い | 旧 MAKOTO の「〜の分も一緒に」 |
  #
  # ⚠ **`birthday` が空の行を「誕生日が無い」と読まない** — 別の姿の行（キュアブライト・
  # キュアアルカナ・シャドウなど）は空で、本来の姿の行が持っている（#31 の 2026-09-05）。
  # なので「演じた役に誕生日があるか」は同じ人の行をまとめて見る（→ `ChatPrecure#same_person`）。
  # ⚠ 同じ声優が別の姿の行にも載るので、声優は 1 人 1 回にまとめる。
  class BirthdaySource
    include Package
    include ChatPrecure

    # @param rules [Hash] `types`（種類 → type）・`people`（種類 → girl_name → type）・`skip_dates`（`MM-DD`）
    def initialize(repository:, girls:, timetable:, rules:)
      @repository = repository
      @fetch = girls
      @timetable = timetable
      @types = rules[:types]
      @people = rules[:people] || {}
      @skip_dates = rules[:skip_dates] || []
    end

    def call(time = nil)
      time ||= Time.now
      index = @timetable.index_at(time)
      return nil unless index
      date = date_of(time)
      return skip('girls unavailable') unless load_girls
      list = targets(date)
      return nil unless list[index]
      return render(list[index], date, index) || skip("no script for #{type_for(list[index])}")
    end

    # cure-api から誕生日の一覧が引けるか（`makoto birthday preview` が先に確かめる）。
    def girls_available?
      return !load_girls.nil?
    end

    # 枠の時刻が属する日（時刻表の時間帯で数える）。
    def date_of(time)
      return @timetable.timezone.utc_to_local(time.getutc).to_date
    end

    # その日に祝う人（枠の順）。⚠ プリキュアが先、声優が後。
    #
    # @return [Array<Hash>] `{kind:, girl:}`
    def targets(date)
      return [] if @skip_dates.include?(date.strftime('%m-%d'))
      key = "#{date.month}/#{date.day}"
      precures = girls.select {|girl| girl['birthday'].to_s == key}
      casts = girls.select {|girl| girl['cast_birthday'].to_s == key}
      # ⚠ 誕生日を持つ行を先に並べてからまとめる（本来の姿の行で祝う）。
      casts = casts.sort_by {|girl| own_birthday?(girl) ? 0 : 1}
        .uniq {|girl| CureApiService.normalize(girl['cast_name'])}
      precures = precures.map {|girl| {kind: 'precure', girl: girl}}
      casts = casts.map {|girl| {kind: role_birthday?(girl) ? 'cast' : 'cast_only', girl: girl}}
      return precures + casts
    end

    # 対象に当てる原稿の type。🔴 **人で当てる原稿が先**（`cast_only` は `cast` の表を見る）。
    def type_for(target)
      table = target[:kind] == 'precure' ? @people['precure'] : @people['cast']
      return (table || {})[target[:girl]['girl_name'].to_s] || @types[target[:kind]]
    end

    # その日の原稿の候補。⚠ `YYYY-MM-DD` → `MM-DD` → 日付なし の順で、最初に当たった段だけ。
    def scripts(type, date)
      [
        @repository.on_date(date.month, date.day, type: type, year: date.year),
        @repository.on_date(date.month, date.day, type: type),
        @repository.undated(type: type),
      ].each do |records|
        rows = records.all.sort_by {|row| row[:slug].to_s}
        return rows if rows.any?
      end
      return []
    end

    def render(target, date, index = 0)
      type = type_for(target)
      script = Rotation.pick(scripts(type, date), date.jd + index)
      unless script
        logger.warn(post: Birthday::NAME, type: type, girl: target[:girl]['girl_name'],
          message: 'no script')
        return nil
      end
      lines = [fill(script[:body], target[:girl]), tags(target, date)]
      return lines.map {|line| Text.utf8(line, 'BirthdaySource#render')}.join("\n")
    end

    # 🔴 **`#生誕祭` 系のタグはコードが付ける**（コミュニティの文化そのもの・#31 の 2026-10-01）。
    # ⚠ 名前の空白・記号は詰める（`本名 陽子` → `本名陽子`）。
    def tags(target, date)
      name = target[:kind] == 'precure' ? target[:girl]['precure_name'] : target[:girl]['cast_name']
      name = name.to_s.gsub(/[^\p{L}\p{N}_]/, '')
      return "#生誕祭 ##{name}生誕祭 ##{name}生誕祭#{date.year}"
    end

    private

    # ⚠ 声優の名前の空白は詰める（cure-api は「渕上 舞」・本文は「渕上舞さん」・2026-12-09 オーナー）。
    # ⚠ 声優の欄には、舞台の男子プリキュアを演じる俳優さんも入っている（原稿は「声」に触れない）。
    def fill(body, girl)
      return body.to_s
          .gsub('{precure_name}', girl['precure_name'].to_s)
          .gsub('{cast_name}', girl['cast_name'].to_s.gsub(/[[:space:]]/, ''))
    end

    # その行自身が誕生日を持つか。
    def own_birthday?(girl)
      return !girl['birthday'].to_s.strip.empty?
    end

    # 演じた役（同じ人の行のどれか）に誕生日があるか。
    def role_birthday?(girl)
      return same_person(girl).any? {|row| own_birthday?(row)}
    end

    # 枠ごとに 1 回だけ引く（`same_person` が人の数だけ `girls` を呼ぶので、その間は同じ一覧）。
    # 🔴 **引けなければ見送る**（warning・#31 の 2026-12-09）。⚠ 次の枠でまた引きに行く。
    #
    # ⚠ **空の一覧・`M/D` の誕生日が 1 つも無い一覧も「引けない」と読む**（v1.4.0 のリリース前レビューの黄 1）—
    # 「今日は誰もいない」と区別が付かず、毎日黙って 0 件になる。
    def load_girls
      rows = @fetch.call
      raise Ginseng::GatewayError, 'cure-api: /girls is empty' if rows.empty?
      unless rows.any? {|girl| girl['birthday'].to_s.match?(%r{\A\d{1,2}/\d{1,2}\z})}
        raise Ginseng::GatewayError, 'cure-api: /girls has no M/D birthdays'
      end
      @rows = rows
      return @rows
    rescue => e
      @rows = nil
      logger.warn(post: Birthday::NAME, message: 'girls unavailable', error_class: e.class.name,
        error: e.message)
      return nil
    end

    def girls
      return @rows || load_girls || []
    end

    # 🔴 **見送ったことを `makoto status` に残す**（v1.4.0 のリリース前レビューの黄 1・#31 の「見送って ⚠ で出す」）。
    # ⚠ 常駐の枠（`call`）からだけ呼ぶ（下見は痕跡を書かない）。
    def skip(reason)
      Heartbeat.record_skipped(post: Birthday::NAME, reason:)
      return nil
    rescue => e
      logger.warn(post: Birthday::NAME, message: 'cannot record the skip', error: e.message)
      return nil
    end
  end
end
