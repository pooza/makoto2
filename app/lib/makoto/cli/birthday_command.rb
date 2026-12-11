module Makoto
  # 誕生日のお祝いの下見（#31）。⚠ 投稿はしない。cure-api は引く。
  class BirthdayCommand < Thor
    include Package

    DEFAULT_DAYS = 7

    def self.exit_on_failure?
      return true
    end

    option :date, type: :string, desc: '下見を始める日付（既定は投稿のタイムゾーンでの今日）。YYYY-MM-DD'
    option :days, type: :numeric, default: DEFAULT_DAYS, desc: '表示する日数'
    desc 'preview', '誕生日のお祝いを数日ぶん表示する（投稿はしない）'
    def preview
      days = options[:days].to_i
      raise Ginseng::ValidateError, "日数は 1 以上で指定してください（#{days}）" unless days.positive?
      # ⚠ `Date.today` はホストのタイムゾーン。UTC のホストで 09:00 JST より前に回すと、
      # 投稿とは違う前日から始まる。投稿と同じ日付の決め方にそろえる。
      start = options[:date] ? Date.parse(options[:date]) : birthday.source.date_of(Time.now)
      # 🔴 **cure-api が引けなければ、0 件を並べずに止める**（v1.4.0 のリリース前レビューの黄 4・
      # `track singers` の #742 と同じ）。「その週は誕生日が無い」と誤って読ませない。
      unless birthday.source.girls_available?
        raise Ginseng::GatewayError, 'cure-api の /girls が引けません（誕生日が読めない）'
      end
      start.upto(start + days - 1) {|date| dump(date)}
    rescue Date::Error
      warn "日付が読めません（#{options[:date]}）"
      exit 1
    rescue Ginseng::ValidateError, Ginseng::ConfigError, Ginseng::GatewayError => e
      warn e.message
      exit 1
    end

    private

    def dump(date)
      times = birthday.timetable.times(date)
      targets = birthday.source.targets(date)
      puts "#{date}: #{targets.size} 件"
      warn "⚠ 枠（#{times.size}）より多い。#{times.size} 件目より後は出ない" if targets.size > times.size
      targets.first(times.size).each_with_index do |target, index|
        name = target[:girl]['girl_name']
        type = birthday.source.type_for(target)
        puts "--- #{times[index].strftime('%H:%M')} #{target[:kind]} #{name}（#{type}）"
        puts birthday.source.render(target, date, index) || '⚠ 原稿がありません（見送り）'
      end
      return nil
    end

    def birthday
      @birthday ||= Birthday.new
      return @birthday
    end
  end
end
