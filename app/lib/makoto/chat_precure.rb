module Makoto
  # cure-api の `/girls` の行を、人ごとにまとめる（→ `ChatTools#lookup_precure`）。
  # ⚠ `ChatTools` から切り出した（#675 で `Metrics/ClassLength` に当たった）。
  # ⚠ `girls` は取り込む側のもの。
  module ChatPrecure
    private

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
  end
end
