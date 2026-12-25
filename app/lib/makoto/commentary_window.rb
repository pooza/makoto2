module Makoto
  # 🔴 **キュアスタ！の「実況の時間」**（#172 / #255）。⚠⚠ **MAKOTO は割り込まない** —
  # **増幅であって制度化ではない**（→ [design.md](../../../docs/design.md)「コミュニティ・文化に資する」）。
  #
  # 🔴 **実況は 1 つではない。性格はまったく同じで、違うのは強さだけ**（2026-09-05・オーナー）。
  # ⚠⚠ **別の性格なら別の仕掛けを作るが、同じ性格なので同じ仕掛けに強さの軸を足した**（#255）。
  #
  # | 強さ | ふるまい | 窓 |
  # | --- | --- | --- |
  # | `strong` | 🔴 **重なる枠があれば起動を拒否する**（`Scheduler.validate_window`） | ニチアサ |
  # | `weak` | ⚠ **投稿は止めない。起動ログと下見で警告する**（`Scheduler.weak_conflicts`） | 夜実況・振り返り・MX 再放送 |
  #
  # ⚠ **ここが持つのは「自分から出す投稿」の側だけ。**⚠⚠ **呼びかけへの応答を返すか
  # どうかは別の話**で、そちらは #172 が扱う（**出さない ＝ 黙る、ではない**）。
  #
  # ⚠⚠ **枠を決める人が docs を読んでいるとは限らない。**⚠ **`Announcement#validate` と
  # 同じ判断で、設定の側で止める** — 🔴 **重なったことに気づくのは、人が話している
  # ところへ定型文を差し込んだ後**なので、起動時に落とすほうが早い。
  #
  # ⚠ **終わりは含まない（半開区間）。**09:00 ちょうどは窓の外（→ `Timetable`）。
  class CommentaryWindow
    include Package

    PREFIX = '/commentary'.freeze

    # 1 日ぶんの分。⚠ 時計の比較を分に均すためだけに使う。
    MINUTES_OF_DAY = 1440

    STRENGTHS = ['strong', 'weak'].freeze

    # ⚠ **曜日を省いた窓は毎日。**0 が日曜（`Time#wday` と同じ）。
    EVERY_DAY = (0..6).to_a.freeze

    # 設定に書いた窓のすべて。
    #
    # 🔴 **1 つも無ければ落とす。**⚠⚠ **空の配列だと検査がどの枠も通し、黙って無効になる**
    # （schema は `minItems` で報告するが、`MakotoDaemon#validate_config` は記録して起動を続ける・#99）。
    def self.all
      entries = Config.instance["#{PREFIX}/windows"]
      unless entries.is_a?(Array) && entries.present?
        raise Ginseng::ConfigError, 'commentary: windows must be a non-empty list'
      end
      return entries.map {|entry| new(entry)}
    end

    def self.strong
      return all.select(&:strong?)
    end

    # どれかの時刻が強い窓の中か（#599）。⚠ チャットの返事は「受けた時」と「いま」を渡す —
    # 窓の終わり際に受けた返事も、窓が始まった直後に着く返事も、実況の流れに落ちる。
    def self.strong_cover?(*times)
      return strong.any? {|window| times.any? {|time| window.cover?(time)}}
    end

    # 🔴 **どれかの時刻が、強さを問わずどれかの窓の中か**（#779・自分から話しかける側）。⚠ 定時の投稿は弱い窓では
    # 止めないが、こちらは人の投稿へ個別に入っていくので、弱い窓でも控える（#739）。
    # 🔴 **窓が 1 つでも読めなければ「中」と答える**（分からないときは話しかけない）。
    def self.any_cover?(*times)
      return all.any? {|window| window.error || times.any? {|time| window.cover?(time)}}
    rescue Ginseng::ConfigError, TZInfo::InvalidTimezoneIdentifier
      return true
    end

    # ⚠ **検査できる弱い窓だけ。**壊れた弱い窓は `broken_weak` が拾う。
    def self.weak
      return all.select(&:weak?).reject(&:error)
    end

    # 🔴 **壊れた弱い窓**（時計・曜日の誤り）。⚠⚠ **弱い窓は警告のための窓なので、壊れていても
    # 投稿を止めない**（v0.9.0 のリリース前レビューの黄）— 止めないときに失うのは警告だけ、止めたときに
    # 失うのは日常の投稿全部で、釣り合わない。⚠ **黙らせもしない**（起動ログ・`config:lint`・下見で言う）。
    # ⚠ **強さの綴り誤りは別**（`strength` が落とす）— 強い窓のつもりだったかもしれないので、閉じる側に倒す。
    def self.broken_weak
      return all.select(&:weak?).select(&:error)
    end

    # 🔴 **弱い窓の検査から外す枠**（2026-11-06・オーナー判断）。⚠⚠ **バースデーライブ当日は
    # 場そのものが違う。**⚠ **強い窓には効かない。**
    #
    # ⚠ **省いてよい設定**（#77 の規約・v0.9.0 のリリース前レビューの黄）。⚠⚠ **素で読むと、消しただけで
    # `ConfigError` になり、日常の枠が全部登録を見送られていた**（警告のための設定で投稿が止まる）。
    def self.weak_exempt?(name)
      config = Config.instance
      return false unless config.key?("#{PREFIX}/weak_exempt")
      return Array(config["#{PREFIX}/weak_exempt"]).map(&:to_s).include?(name.to_s)
    end

    # 下見（`morning slot` / `song slot`）に出す行。⚠ **弱い窓との重なりはここで見える**
    # （常駐は止めないので、枠を動かす PR の時点で気づく口）。
    def self.summary(job)
      lines = ['実況の窓:'] + all.map {|window| "  #{window.error ? window.name : window}"}
      Scheduler.weak_conflicts(job).each do |window|
        lines.push("  ⚠ 弱い窓と重なる: #{window}（投稿は止めない）")
      end
      broken_weak.each do |window|
        lines.push("  ⚠ 弱い窓が壊れていて検査できない: #{window.error.message}")
      end
      return lines
    end

    # @param entry [Hash] 設定の 1 件（`name` / `weekdays` / `start` / `finish` / `strength`）
    def initialize(entry)
      @entry = (entry || {}).to_h.transform_keys(&:to_s)
    end

    def name
      return @entry['name'].to_s
    end

    # 🔴 **知らない強さなら落とす。**⚠⚠ **`strong?` も `weak?` も偽になり、どちらの検査も黙って素通りする。**
    def strength
      value = @entry['strength'].to_s
      return value if STRENGTHS.include?(value)
      raise Ginseng::ConfigError,
        "commentary: #{name}: strength must be #{STRENGTHS.join(' or ')} (got '#{value}')"
    end

    # 窓の書き方の誤り（`ConfigError`）。⚠ **無ければ nil。**曜日・時計・強さを 1 度ずつ読んで確かめる。
    def error
      weekdays
      start_minutes
      finish_minutes
      strength
      return nil
    rescue Ginseng::ConfigError => e
      return e
    end

    def strong?
      return strength == 'strong'
    end

    def weak?
      return strength == 'weak'
    end

    # ⚠ **曜日。0 が日曜**（`Time#wday` と同じ）。⚠ **省くと毎日**（夜実況）。
    #
    # 🔴 **範囲の外なら落とす**（Codex の P2）。⚠⚠ **`7` のような値だと `cover?` が
    # 何にも当たらなくなり、検査そのものが黙って無効になる。**⚠ **schema は誤りを
    # 報告するが、`MakotoDaemon#validate_config` は記録して起動を続ける**（#99）ので、
    # **ここで落とさないと fail-open になる。**⚠ **空の配列も同じ**（どの日にも当たらない）。
    def weekdays
      return EVERY_DAY unless @entry.key?('weekdays')
      values = Array(@entry['weekdays'])
      if values.empty? || values.any? {|v| !v.is_a?(Integer) || !v.between?(0, 6)}
        raise Ginseng::ConfigError,
          "commentary: #{name}: weekdays must be a list of 0..6 (got '#{@entry['weekdays']}')"
      end
      return values.uniq.sort
    end

    def timezone
      @timezone ||= TZInfo::Timezone.get(config['/scheduler/timezone'])
      return @timezone
    end

    # その時刻が窓の中か。⚠ **曜日も見る**（平日の 08:30 は窓ではない）。
    def cover?(time = nil)
      time ||= Time.now
      local = timezone.utc_to_local(time.getutc)
      return false unless weekdays.include?(local.wday)
      minutes = (local.hour * 60) + local.min
      return start_minutes <= minutes && minutes < finish_minutes
    end

    # その枠が窓に落ちるか。⚠⚠ **枠は日付を区別しない**ので、⚠ **該当する曜日を
    # 作って当てる**（→ `Timetable#times`）。
    #
    # 🔴 **見るのは曜日ごとに 2 週ぶん**（Codex の P2）。⚠⚠ **夏時間の切り替え日には「存在しない
    # 時刻」がある**ので、⚠ **切り替え日だけを見ると、枠の時刻が切り替わりの瞬間へ
    # 寄せられて窓から外れ、検査が黙って素通りする**（`Timetable#instant`）。
    # ⚠ **切り替えが 2 週続くことは無い**ので、2 つ見れば必ず普通の週が入る。
    # ⚠⚠ **`Asia/Tokyo` に夏時間は無いが、タイムゾーンの正本を設定に持つ以上ここで守る**
    # （`Timetable` と同じ判断）。
    def conflict?(timetable)
      return sample_dates.any? do |date|
        timetable.times(date).any? {|time| cover?(time)}
      end
    end

    def to_s
      return '%{name} %{days} %{start}-%{finish} %{strength} (%{timezone})' % {
        name: name,
        days: weekdays == EVERY_DAY ? 'every day' : weekdays.map {|v| Date::DAYNAMES[v]}.join(','),
        start: @entry['start'],
        finish: @entry['finish'],
        strength: strength,
        timezone: timezone.identifier,
      }
    end

    private

    # 該当する曜日ごとに、直近の日と翌週。⚠ **今日がその曜日なら今日**（過去の日付を作らない）。
    def sample_dates
      today = timezone.utc_to_local(Time.now.getutc).to_date
      return weekdays.flat_map do |weekday|
        first = today + ((weekday - today.wday) % 7)
        [first, first + 7]
      end
    end

    def start_minutes
      @start_minutes ||= parse_clock(@entry['start'], :start)
      return @start_minutes
    end

    # ⚠ **終わりが始まりより後であること。**⚠⚠ **逆に書かれた窓は「常に外」になり、
    # 検査そのものが黙って効かなくなる**（`00:00` 幅の窓も同じ）。
    def finish_minutes
      return @finish_minutes if @finish_minutes
      minutes = parse_clock(@entry['finish'], :finish)
      reject_reversed_window if minutes <= start_minutes
      @finish_minutes = minutes
      return @finish_minutes
    end

    def reject_reversed_window
      raise Ginseng::ConfigError,
        "commentary: #{name}: finish (#{@entry['finish']}) must be after start (#{@entry['start']})"
    end

    # 'HH:MM' を分にする。⚠ **規則は `Timetable#parse_clock` と同じ**（時計の書き方を
    # 設定の中で 2 つにしない）。
    def parse_clock(value, key)
      unless (matches = value.to_s.match(/\A(\d{1,2}):(\d{2})\z/))
        raise Ginseng::ConfigError, "commentary: #{name}: #{key} must be 'HH:MM' (got '#{value}')"
      end
      minutes = (matches[1].to_i * 60) + matches[2].to_i
      unless matches[1].to_i.between?(0, 23) && matches[2].to_i.between?(0, 59)
        raise Ginseng::ConfigError, "commentary: #{name}: #{key} is out of range ('#{value}')"
      end
      return minutes % MINUTES_OF_DAY
    end
  end
end
