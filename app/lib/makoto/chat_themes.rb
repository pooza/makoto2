module Makoto
  # `search_songs` の曲に、どの作品のオープニング・エンディング・挿入歌だったかを添える（#757 → `ChatTools`）。
  # 引く先は cure-api の `/themes`（pooza/cure-api#445）。⚠ `list` / `logger` などは取り込む側のもの。
  #
  # 🔴 **当たらない曲には何も付けない**（「主題歌ではない」ではなく「載っていない」）。
  # 🔴 **劇中で歌った人（`singer`）も渡す。**曲名で突き合わせるので、同じ曲のカバー（宮本佳那子さんの
  # 「HUGっと!未来☆ドリーマー」など）にも付く。名義が違うことを、読む側が見分けられるようにする。
  # ⚠ 引けなくても道具は止めない（役割を付けずに返す）。🔴 **引けなかったことはモデルに伝える**
  # （#802 → `ChatToolNotes`）。
  module ChatThemes
    INSTRUMENTAL = '（インストゥルメンタル）'.freeze
    # 🔴 **同じ題の別の曲**（題 => その題で役割を付けない名義）。曲名だけで当てるので、ここに無いと別の曲の役割が付く。
    # ⚠ 同じ曲のカバーは書かない（役割を付けてよい）。「ここにいるよ」は作詞・作曲が違う（宮本佳那子さんの盤と、
    # Max Heart の挿入歌・v1.5.0 のリリース前レビュー）。
    NAMESAKES = {'ここにいるよ' => ['宮本佳那子']}.freeze
    # 曲名の末尾の但し書き。括弧書きのほか、括弧の後ろに続く `(TVサイズ)Type.Ⅰ` と `for the Movie`（#788）。
    TYPE_NOTE = /(?<![[:alpha:]])Type\.?[[:space:]]*[IVXⅠ-Ⅻ]+/i
    MOVIE_NOTE = /[[:space:]]for the Movie/i
    LAST_NOTE = /(?:#{TrackName::BRACKETS}|#{TYPE_NOTE}|#{MOVIE_NOTE})[[:space:]]*\z/
    # 供給元と cure-api で別の文字が使われている記号（`Dokkin◇` と `Dokkin♢`・#788）。
    # 🔴 **突き合わせるときだけ落とす。**`TrackImporter::NOISE` や別名の表に足すと、選曲の同一視まで動く。
    DIAMONDS = '◇♢'.freeze
    # 盤によって表記が違う主題歌（正規化した後の鍵の一部 => 寄せる先・#788）。🔴 **曲名を特定できる長さで書く**
    # （`夢見る` だけでは別の曲まで寄る）。⚠ 「夢見る奇跡たち」は誤記（→ `seed/track_corrections.yaml`）。cure-api の側は
    # 2026-12-21 に直したが、カバー盤に残っている。
    SPELLINGS = {
      'ガンバランスdeダンス夢見る' => 'ガンバランスdeダンス夢みる',
      'ワンダーウインターヤッター' => 'ワンダーウィンターヤッター',
      'ムリムリありありinじゃあない' => 'ムリムリありありinじゃぁない',
    }.freeze

    private

    # `search_songs` が返す 1 行。⚠ 役割の無い曲には `themes` のキーごと付けない。
    def song_row(track, index)
      song = {
        title: track[:name],
        artist: track[:artist_name],
        album: track[:collection_name],
        released: track[:release_date]&.to_s,
      }
      themes = themes_of(track, index)
      return themes.empty? ? song : song.merge(themes:)
    end

    # 曲 => 添える役割の並び。⚠ 無ければ空配列。
    def themes_of(track, index)
      keys = theme_keys(track[:name])
      return [] if namesake?(keys, track[:artist_name])
      key = keys.find {|k| index[:exact].key?(k)}
      return index[:exact][key] if key
      return index[:base][keys.last] || []
    end

    def namesake?(keys, artist)
      artist = CureApiService.normalize(artist.to_s)
      return NAMESAKES.any? do |title, artists|
        next false unless keys.include?(theme_key(title))
        artists.any? {|name| artist.include?(name)}
      end
    end

    # 突き合わせる鍵を、詳しいものから順に並べる。
    #
    # 🔴 **但し書きは末尾から 1 つずつ落とす。**一度に全部落とすと、`DANZEN! ふたりはプリキュア(Ver.Max Heart)(映画サイズ)`
    # が無印の曲に、`~Hybrid ver.~ (『…』より)` が前期の曲に当たる（別の作品・別の時期の役割になる）。
    def theme_keys(name)
      names = [name.to_s]
      names.push(names.last.sub(LAST_NOTE, '')) while names.last.match?(LAST_NOTE)
      names.push(TrackName.base(name))
      return names.map {|value| theme_key(value)}.reject(&:empty?)
    end

    def theme_key(name)
      key = TrackImporter.dedupe_key(name).delete(DIAMONDS)
      SPELLINGS.each {|from, to| key = key.sub(from, to)}
      return key
    end

    def themes_index
      return index_themes(theme_list('themes'), series_titles)
    rescue => e
      theme_list_failed('themes', e)
      note(ChatToolNotes::THEMES_NOTE)
      return {exact: {}, base: {}}
    end

    # 作品の鍵 => 作品名。⚠ 引けなければ空（役割は捨てず、作品は鍵のまま渡す・#802）。
    def series_titles
      return theme_list('series').to_h {|series| [series['key'], series['title']]}
    rescue => e
      theme_list_failed('series', e)
      note(ChatToolNotes::SERIES_NOTE)
      return {}
    end

    def theme_list_failed(path, error)
      logger.warn(chat: 'tool', list: path, message: 'unavailable',
        error_class: error.class.name, reason: list_reason(error))
      report_error(error, chat: 'tool', list: path) unless error.is_a?(self.class::BackingOff)
    end

    # 🔴 **cure-api のどれかの一覧が引けなかった直後なら、続けて待ちに行かない**（待ちが一覧の数だけ伸びる・#680 の B1）。
    # ⚠ 前に引けた一覧があれば、期限が切れていてもそれを使う。
    def theme_list(path)
      return list(path) if @lists.values.none? {|state| backing_off?(state[:failed_at])}
      return @lists.dig(path, :records) if @lists.dig(path, :records)
      raise self.class::BackingOff, 'cure-api: backing off'
    end

    def index_themes(records, titles)
      index = {exact: {}, base: {}}
      usable_themes(records).each do |record|
        title = record['title']
        row = theme_row(record, titles)
        {
          exact: theme_key(title),
          base: theme_key(TrackName.base(title)),
        }.each {|kind, key| (index[kind][key] ||= []).push(row)}
      end
      return index
    end

    # 🔴 **形の崩れた行だけを飛ばす**（1 行のために、全曲の役割を消さない）。⚠ 飛ばしたことは残す。Sentry へは 1 回だけ。
    def usable_themes(records)
      usable, broken = records.partition do |record|
        record['title'].is_a?(String) && !record['title'].empty?
      end
      return usable if broken.empty?
      logger.warn(chat: 'tool', list: 'themes', message: 'broken rows', count: broken.size)
      unless @broken_themes_reported
        @broken_themes_reported = true
        error = Ginseng::GatewayError.new("themes: #{broken.size} broken rows")
        report_error(error, chat: 'tool', list: 'themes')
      end
      return usable
    end

    # ⚠ 劇中で歌の無い演奏だけが流れた曲は、題の末尾の印を役割のほうへ移す。
    def theme_row(record, titles)
      role = record['role'].to_s
      role += INSTRUMENTAL if record['title'].end_with?(INSTRUMENTAL)
      return {
        series: titles[record['series']] || record['series'],
        role:,
        period: record['period'].presence,
        singer: record['singer'].presence,
      }.compact
    end
  end
end
