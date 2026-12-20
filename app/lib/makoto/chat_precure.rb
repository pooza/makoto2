module Makoto
  # cure-api の `/girls` の行を、人ごとにまとめる（→ `ChatTools#lookup_precure`）。
  # ⚠ `ChatTools` から切り出した（#675 で `Metrics/ClassLength` に当たった）。
  # ⚠ `girls` は取り込む側のもの。
  module ChatPrecure
    PRECURE_LIMIT = 5
    # `/girls` のうち、名前で当てる列。
    GIRL_NAME_KEYS = ['precure_name', 'human_name', 'cast_name'].freeze

    private

    # 1 人ぶんの結果（→ `ChatTools#lookup_precure`）。空の項目は付けない。
    def precure_row(girl)
      same = same_person(girl)
      forms = same.map {|other| other['precure_name']}
      return {
        precure: girl['precure_name'],
        name: girl['human_name'],
        cast: girl['cast_name'],
        forms: forms.size > 1 ? forms : nil,
        favorites: favorites_of(same),
        catchphrase: text_of(girl, 'catchphrase'),
        color: fact_of(girl, same, 'color'),
        motif: fact_of(girl, same, 'motif'),
        # 🔴 **cure-api の `title` は作品名ではなく称号**（「光の使者」など・101 人中 25 人）なので渡さない。
        # ⚠ 作品名と取り違えて答えていた（v1.2.0 のリリース前レビューの赤）。
        **impression_of(girl, same),
      }.compact
    end

    # 真琴の感想（→ `Impressions`・#762）。⚠ 原稿は 1 人に 1 つなので、引いた姿に無ければ同じ人の別の姿のものを添える。
    def impression_of(girl, rows)
      @impressions ||= Impressions.new
      return [girl, *rows].filter_map {|row| @impressions.find(row['girl_name'])}.first || {}
    end

    # 同じ人の行（自分を含む）。🔴 **名前で決め打ちしない**（新しい作品で増えても追いつく・#707）。
    def same_person(girl)
      key = person_key(girl)
      return girls.select {|other| person_key(other) == key}
    end

    # 同じ人かを決める組（変身前の名前と声優）。
    # ⚠ どちらかが空の行はまとめない（取り違えるより、別の人として返す）。
    def person_key(girl)
      key = [girl['human_name'], girl['cast_name']].map {|value| CureApiService.normalize(value)}
      return key.none?(&:empty?) ? key : [girl['girl_name'] || girl['precure_name']]
    end

    # 好きなもの・趣味（cure-api の `favorites`・#675）。⚠ 別の姿の行にしか無いことがある
    # （キュアアルカナ・シャドウは空・キュアアルカナは「アイス」）ので、同じ人の行を合わせる。
    # ⚠ 全員ぶんは揃っていない。空なら nil（「無い」ではなく「載せていない」）。
    def favorites_of(rows)
      favorites = rows.flat_map {|row| Array(row['favorites'])}.map {|value| value.to_s.strip}
      favorites = favorites.reject(&:empty?).uniq
      return favorites.empty? ? nil : favorites
    end

    # 名乗り・テーマカラー・モチーフ（cure-api の `catchphrase` / `color` / `motif`・#738・cure-api#400）。
    # ⚠ 空なら nil（「無い」ではなく「載せていない」）。
    def text_of(row, key)
      value = row[key].to_s.strip
      return value.empty? ? nil : value
    end

    # 🔴 **名乗りは姿ごと**（キュアブルームとキュアブライトで違う）なので引いた行のものだけを渡す（→ `text_of`）。
    # テーマカラー・モチーフは人のものとして、引いた行に無ければ同じ人の別の姿から補う。
    def fact_of(girl, rows, key)
      return text_of(girl, key) || rows.filter_map {|row| text_of(row, key)}.first
    end
  end
end
