module Makoto
  # `search_songs` の曲に、どの作品のオープニング・エンディング・挿入歌だったかを添える（#757 → `ChatTools`）。
  # 引く先は cure-api の `/themes`（pooza/cure-api#445）。⚠ `list` / `logger` などは取り込む側のもの。
  #
  # 🔴 **当たらない曲には何も付けない**（「主題歌ではない」ではなく「載っていない」）。
  # 🔴 **劇中で歌った人（`singer`）も渡す。**曲名で突き合わせるので、同じ曲のカバー（宮本佳那子さんの
  # 「HUGっと!未来☆ドリーマー」など）にも付く。名義が違うことを、読む側が見分けられるようにする。
  # ⚠ 引けなくても道具は止めない（役割を付けずに返す）。
  module ChatThemes
    INSTRUMENTAL = '（インストゥルメンタル）'.freeze
    LAST_BRACKET = /(?:#{TrackName::BRACKETS})[[:space:]]*\z/

    private

    # 曲名 => 添える役割の並び。⚠ 無ければ空配列。
    def themes_of(name, index)
      keys = theme_keys(name)
      key = keys.find {|k| index[:exact].key?(k)}
      return index[:exact][key] if key
      return index[:base][keys.last] || []
    end

    # 突き合わせる鍵を、詳しいものから順に並べる。
    #
    # 🔴 **括弧書きは末尾から 1 つずつ落とす。**一度に全部落とすと、`DANZEN! ふたりはプリキュア(Ver.Max Heart)(映画サイズ)`
    # が無印の曲に、`~Hybrid ver.~ (『…』より)` が前期の曲に当たる（別の作品・別の時期の役割になる）。
    def theme_keys(name)
      names = [name.to_s]
      names.push(names.last.sub(LAST_BRACKET, '')) while names.last.match?(LAST_BRACKET)
      names.push(TrackName.base(name))
      return names.map {|value| TrackImporter.dedupe_key(value)}.reject(&:empty?)
    end

    def themes_index
      records = theme_list('themes')
      titles = theme_list('series').to_h {|series| [series['key'], series['title']]}
      return index_themes(records, titles)
    rescue => e
      logger.warn(chat: 'tool', list: 'themes', message: 'unavailable', error_class: e.class.name)
      return {exact: {}, base: {}}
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
      records.each do |record|
        title = record['title'].to_s
        next if title.empty?
        row = theme_row(record, titles)
        {
          exact: TrackImporter.dedupe_key(title),
          base: TrackImporter.dedupe_key(TrackName.base(title)),
        }.each {|kind, key| (index[kind][key] ||= []).push(row)}
      end
      return index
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
