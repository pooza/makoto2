module Makoto
  # `search_songs` が調べきれなかったことを、モデルに伝える（#802 → `ChatTools`）。
  # ⚠ `search_songs` は取り込む側のもの。
  #
  # 🔴 **黙って落とさない。**役割やあだ名を引けなかったことを伝えないと、「主題歌の一覧に載っていない曲」や
  # 「曲が無い」と読みうる（`read_news` の `note` と同じ考え方）。
  # ⚠ 添えるのは調べきれなかったことがあるときだけ。ふだんの形（曲の並び）は変えない。
  module ChatToolNotes
    THEMES_NOTE = '曲がどの作品で使われたかの一覧を引けなかった。themes が無いことを根拠に「主題歌ではない」と断定しない'.freeze
    SERIES_NOTE = '作品名の一覧を引けなかった。themes の series は作品名ではなく内部の記号なので、口にせず、記号から作品名を推測もしない'.freeze
    NICKNAME_NOTE = '歌手のあだ名の辞書を引けず、語のまま探した。語があだ名かもしれないので、見つからなくても「曲が無い」と断定しない'.freeze

    private

    # 渡す中身と、曲の数。
    def songs_with_notes(query)
      @notes = []
      rows = search_songs(query)
      return [@notes.empty? ? rows : {songs: rows, notes: @notes}, rows.size]
    ensure
      @notes = nil
    end

    # ⚠ 相手の語を入れない（決まった文だけ）。
    def note(text)
      @notes&.push(text)
    end
  end
end
