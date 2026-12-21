module Makoto
  # 日常の曲紹介（#16）。**絞り込んだ 4 機能のひとつ**で、**日常の活動の 2 本目**
  # （1 本目は朝挨拶 → `Morning`）。
  #
  # ⚠⚠ **目的は「曲名を挙げる」ことではなく「リンク付きで曲そのものを紹介する」**
  # （2026-08-02 決定・#34 → #16）。🔴 **聴ける形で届けるのが目的**なので、
  # ⚠ **配信に無い曲が母集合から漏れるのは欠陥ではなく仕様**
  # （→ [track-corpus.md](../../../docs/track-corpus.md)）。
  #
  # | 枠 | 時刻 | 中身 |
  # | --- | --- | --- |
  # | `song` | 12:00 / 15:30 / 19:00 | 前置き（`song` の原稿）＋ 抽選した 1 曲（→ `SongSource`） |
  #
  # ⚠ **1 日 3 本**（2026-09-10・オーナー判断・#292）。⚠⚠ **朝挨拶と合わせて 4 本/日**で、
  # **旧アカウントの平常時 5〜7 投稿/日 よりはまだ控えめ** — 🔴 **寡黙な真琴の register に
  # 合わせた**（応答可の平均 12.4 字 → [makoto-persona-base.md](../../../docs/makoto-persona-base.md)）。
  # ⚠ **かつては 1 日 2 本（12:00 / 19:00・2026-09-04）。**昼と夜は据え置き、間に 1 本足した。
  #
  # 🔴 **12:00 / 15:30 / 19:00 は、朝挨拶（08:00）・予告（10:00）・ニチアサ実況の窓
  # （日曜 08:30〜09:00）のどれとも重ならない。**⚠⚠ **窓の検査は `Scheduler#register`**
  # （**自分から出す投稿すべてに掛ける** → `CommentaryWindow`）。
  #
  # ## 🔴 最後の枠が 19:00 なのは、20:00 が夜実況だから（#254）
  #
  # ⚠⚠ **キュアスタ！の実況は 1 つではない。**⚠ **ニチアサ実況（日曜 08:30〜09:00）と
  # 夜実況（概ね毎晩 20:00〜）があり、🔴 性格はまったく同じで、違うのは強さだけ**
  # （2026-09-05・オーナー）。**どちらも「人が話している場に割り込まない」。**
  #
  # ⚠ **強いほう（ニチアサ）は `CommentaryWindow` が起動を拒否する。**⚠⚠ **弱いほう
  # （夜実況・振り返り・MX 再放送）は投稿を止めず、起動ログと下見で警告するだけ**（#255）—
  # 🔴 **拒否にすると 11/4 の `live-close`（20:00 ちょうど）が道連れで起動しなくなる**
  # （ライブの枠は弱い窓の検査から外してある・`/commentary/weak_exempt`）。
  #
  # ## 🔴 ライブが持つ日は黙る
  #
  # ⚠⚠ **11/3 / 11/4 は枠が正面からぶつかる**（`live-open` が 12:00、`live-eve` が
  # 11/3 の 12:00〜20:00 毎正時なので 19:00 にも当たる。15:30 もライブの 8 時間の中）。⚠ **時刻をずらしても解けない** — 🔴 **ライブの進行
  # そのものが 8 時間**なので、**その日に日常の曲を出せば、どの時刻でも割り込む**
  # （→ `SongSource` の「ライブが持つ日は黙る」）。
  #
  # ## ⚠ ハッシュタグは付けない
  #
  # 🔴 **MAKOTO が自分で付けるタグはライブの 1 つだけ**（2026-08-19 決定 →
  # `HashtagSource`）。⚠⚠ **旧アカウントの朝挨拶に 10 年付いていた `#precure_fun` も
  # モロヘイヤのタグ付け**であって、**MAKOTO は出していなかった。**
  # ⚠ **したがってここは `HashtagSource` で包まない**（`Live#tagged` と対称）。
  #
  # 🔴 **ただし「包まない」だけでは守れなかった**（2026-09-08・`0.5` のレビュー）。
  # ⚠⚠ **供給元の曲名が `#` で始まると、投稿はそのタグのタイムラインにも載る**
  # （実データは `#キボウレインボウ#` の 7 行）。⚠ **自分で足していなくても、
  # 結果として付く。**✅ **`TrackPresenter#to_s` が組み上げた本文に
  # 上流の `escape_sigils` を当てて塞いだ**（→ `TrackPresenter#to_s`・#327。⚠ #524 から Mastodon の口）。
  #
  # ## ✅ 最近出した曲は避ける（#41）
  #
  # 🔴 **出した曲を `dedupe_key` で覚え、次の抽選から外す**（→ `TrackHistory`）。
  # ⚠ **書くのは実際に投稿できたときだけ**（→ `SongSource#posted` / `PostingJob#notify`）
  # なので、**下見は履歴を汚さない。**
  #
  # ⚠⚠ **`/song/history/size` を消せば止まる**（#77）。⚠ **母数の小さい `kind`
  # （`instrumental`）は 1 曲あたりの露出が大きい**（→ track-corpus.md）ので、
  # **窓の広さは母集合のいちばん小さい `kind` で決まる**（→ track-corpus.md）。
  class Song
    include Package

    PREFIX = '/song'.freeze

    # ⚠ **冪等キーの前半になるので動かさない**（`song-{枠の時刻 UTC}`）。
    # 原稿の type を変えてもキーが動かないよう、type とは別に持つ。
    NAME = 'song'.freeze

    # @param repository [MessageRepository] テストが差し替えるためだけの口
    # @param tracks [TrackRepository] 同上
    # @param random [Random] 同上（抽選の分布を見るテストはシードを固定する）
    # @param history [TrackHistory] 同上。⚠⚠ **既定は本番の DB を掴む**ので、
    #   🔴 **メモリ DB で走るテストは必ず渡す**（→ `TrackHistoryRepository`）
    def initialize(repository: nil, tracks: nil, random: nil, history: nil)
      @repository = repository
      @tracks = tracks
      @random = random
      @history = history
    end

    # 前置きに使う原稿の type。🔴 **どの `kind` の曲にも付く共通の前置き**（#293）。
    def type
      return config["#{PREFIX}/type"].to_s
    end

    # 🔴 **`kind` ごとの前置きの type**（#293）。`{kind => type}`。
    #
    # ⚠⚠ **抽選で出る曲の約 3 分の 1（35.3%）は歌の無い曲**（`bgm` 23.5% ＋ `karaoke`
    # 5.9% ＋ `instrumental` 5.9%）なので、**1 つの type だと「口ずさむ」のような
    # 前置きが劇伴やカラオケに付く。**
    #
    # ⚠ **`tv_size` は数えない**（🔴 **2026-09-19 に「約 4 割 / 41.2%」から直した** ＝ #315）—
    # **歌のある曲の短縮版なので、この表でも `song_vocal` に束ねてある。**
    #
    # ⚠ **設定が無ければ空**（＝全部の `kind` が共通だけ ＝ #293 より前の形 → #77）。
    # ⚠ **複数の `kind` が同じ type を指してよい**（`vocal` と `tv_size` など）。
    def kind_types
      prefix = "#{PREFIX}/kind_types"
      return config.keys(prefix).to_h {|kind| [kind.to_s, config["#{prefix}/#{kind}"].to_s]}
    end

    # 前置きに使う type の全部（共通 ＋ `kind` ごと）。⚠ **検査と下見のためにある。**
    def prefix_types
      return ([type] + kind_types.values).reject(&:empty?).uniq
    end

    # 🔴 **アルバム名を主役にする `kind`**（→ `TrackPresenter` の「劇伴は…」）。
    #
    # ⚠ **設定が無ければ出さない**（消せば元の挙動に戻る → #77）。⚠⚠ **`optional_config`
    # で読む** — **素の `config[]` はキーが無ければ例外**なので、**「消せば止まる」と
    # 書きながら消すと常駐が起動しない**形になる（#77）。
    def collection_kinds
      return Array(optional_config("#{PREFIX}/collection_kinds", [])).map(&:to_s)
    end

    # 🔴 **この type が記念日に予約されている日は黙る**（Codex の P1 → `SongSource`）。
    #
    # ⚠ **設定が無ければ黙らない**（消せば元の挙動に戻る → #77）。⚠⚠ **ただし
    # 空にすると 11/3 / 11/4 にライブと正面からぶつかる**ので、**消すのは枠を
    # ライブの外へ動かしたときだけ。**
    def quiet_types
      return Array(optional_config("#{PREFIX}/quiet_types", [])).map(&:to_s)
    end

    # 🔴 **直近この本数の曲を避ける**（#41）。⚠ **設定が無ければ避けない**（#77）。
    def history_size
      return optional_config("#{PREFIX}/history/size", 0).to_i
    end

    # ⚠ **出した曲の履歴。**🔴 **枠の名前で分ける**（`NAME` ＝ 冪等キーと同じ根拠）。
    def history
      @history ||= TrackHistory.new(post: NAME, size: history_size, repository: history_repository)
      return @history
    end

    def timetable
      @timetable ||= Timetable.new(
        start: config["#{PREFIX}/timetable/start"],
        finish: config["#{PREFIX}/timetable/finish"],
        interval: config["#{PREFIX}/timetable/interval"],
      )
      return @timetable
    end

    def selector
      @selector ||= MessageSelector.new([type], repository: @repository)
      return @selector
    end

    # 🔴 **`kind` ごとの前置きの選び手**（#293）。⚠ **その `kind` の type だけ**を引く。
    #
    # ⚠⚠ **共通は混ぜない** — 🔴 **枠ごとに「共通」か「種類別」のどちらか一方から引く**
    # （→ `SongSource#pool`・Codex の P2）。🔴 **共通の前置きはどの曲にも合う文だけで
    # 書く**ので、**どの `kind` の枠でも共通の側に当たりうる。**⚠ **種類別が 0 本なら
    # 共通だけになる**（**#293 より前の形より悪くならない**）。
    #
    # ⚠ **書いていない `kind` はここに無い**（＝共通だけ）。
    def kind_selectors
      @kind_selectors ||= kind_types.to_h {|kind, name| [kind, selector_of([name])]}
      return @kind_selectors
    end

    # ⚠ **指定した type だけの選び手。**下見が type ごとの本数を数えるための口。
    def selector_of(types)
      return MessageSelector.new(Array(types).uniq, repository: @repository)
    end

    def lottery
      # ⚠ **`random` の既定は `TrackLottery` 側の `Random.new`** と同じもの。
      @lottery ||= TrackLottery.new(@tracks, random: @random || Random.new, history: history)
      return @lottery
    end

    # 🔴 **語りのトラックの表**（#298）。⚠⚠ **呼ぶたびに作り直す**（#275 — メモすると
    # 常駐が起動したときの表のまま凍る）。⚠ **YAML を 1 日 3 回読むだけ。**
    def spoken_tracks
      return SpokenTracks.new(track_dir)
    end

    # 🔴 **MV の表**（#498）。⚠⚠ **呼ぶたびに作り直す**（#275・語りの表と同じ）。
    def music_videos
      return MusicVideos.new(track_dir)
    end

    # 🔴 **表の置き場は起動時に 1 回だけ設定から読む**（#561）。⚠⚠ **表を作るのは fail-open な `rescue` の内側**
    # （`SongSource#spoken?` / `#video_url`）なので、そこで設定を読むと、設定パスの typo が「表が読めない」に
    # 飲まれて毎枠 warn するだけになる（→ docs/repo-structure.md「fail-open な `rescue` の内側で設定値を読まない」）。
    # ⚠ **メモするのはパスだけ**で、表の中身は呼ぶたびに読み直す（#275）。
    def track_dir
      @track_dir ||= File.join(Environment.dir, config['/track/dir'])
      return @track_dir
    end

    def source
      @source ||= SongSource.new(
        lottery: lottery,
        prefixes: SongSource::Prefixes.of(selector, kind_selectors, spoken: method(:spoken_tracks)),
        timetable: timetable,
        presentation: SongSource::Presentation.of(collection_kinds, videos: method(:music_videos)),
        quiet_types: quiet_types,
      )
      return @source
    end

    def job
      validate
      return PostingJob.new(name: NAME, timetable: timetable, source: source)
    end

    private

    # 🔴 **履歴は曲と同じ DB から読む。**⚠⚠ **`tracks` を差し替えたテストで、履歴だけが
    # 開発用の DB（`tmp/db/makoto.db`）を掴む形にしない** — ⚠ **投入済みのコーパスを
    # 壊すうえ、テストの結果が手元の DB の中身で変わる。**
    #
    # ⚠ **既定（本番）は `nil` を返す**ので、`TrackHistory` が `Database.connection` を掴む。
    def history_repository
      return nil unless @tracks
      return TrackHistoryRepository.new(@tracks.db)
    end

    def validate
      track_dir
      validate_kind_types
      validate_type
      validate_quiet_types
      validate_history
      return nil
    end

    # 🔴 **履歴を起動時に 1 回読む**（#274）。⚠⚠ **`track_history` テーブルが無い
    # （常駐はマイグレーションを流さない）・別名表が壊れている、のどちらも初回の 12:00
    # まで表に出なかった。**⚠ **読むのは `recent_keys`** — **テーブルと別名表の両方を通る。**
    #
    # ⚠ **投稿の瞬間に壊れても枠は落ちない**（→ `TrackHistory#exclude`）ので、
    # **「起動で落ちるか、落ちなければ投稿は出る」の二択になる。**
    #
    # 🔴 **DB の例外だけを受けない**（#350）。⚠⚠ **この経路は別名表
    # （`TrackAliases#load_groups`）も通る**ので、**表がディレクトリ・権限が無い
    # （`Errno::EISDIR` / `EACCES`）、行が Hash でない（`TypeError`）も来る** —
    # ⚠ **`SongSource#spoken?`（#312）と揃える。**⚠ **クラス名を文に入れる**
    # （`rake config:lint` の 1 行だけで、DB か表かが分かるように）。
    def validate_history
      return unless history.enabled?
      history.recent_keys
    rescue => e
      reason = "#{e.class}: #{error_message(e)}"
      raise Ginseng::ConfigError,
        "song: #{PREFIX}/history is not readable (rake migration:run?): #{reason}"
    end

    # 🔴 **`kind` の綴りを間違えたら落とす**（#293）。⚠⚠ **`/track/weight` に無い `kind`
    # を書いても、その `kind` の曲は 1 曲も来ない** — ⚠ **種類別の前置きが黙って
    # 1 本も使われず、共通だけが出続ける**（**投稿は毎日出ているので誰も気づけない**
    # ＝ `validate_type` と同じ壊れ方）。
    #
    # ⚠ **type が空なのも同じく落とす**（**書いたつもりで共通だけになる**）。
    def validate_kind_types
      unknown = kind_types.keys - lottery.weights.keys
      unless unknown.empty?
        raise Ginseng::ConfigError,
          "song: kind '#{unknown.join(', ')}' in #{PREFIX}/kind_types is not a track kind"
      end
      blank = kind_types.select {|_, name| name.empty?}.keys
      return if blank.empty?
      raise Ginseng::ConfigError,
        "song: kind '#{blank.join(', ')}' has no type in #{PREFIX}/kind_types"
    end

    # 🔴 **黙る日の type が実際に予約されていなければ落とす**（Codex の P1）。
    #
    # ⚠⚠ **`/message/anniversary` に無い type を書いても、`quiet?` は永久に false**
    # — ⚠ **検査が黙って無効になり、バースデーライブの開幕に日常の曲が混ざる。**
    # 🔴 **表面化するのは 11/4 の 12:00**（**投稿は取り消せない**）ので、**起動時に落とす。**
    #
    # ⚠ **`Announcement#validate` と同じ判断**（**登録の有無を設定の側で確かめる**）。
    def validate_quiet_types
      missing = quiet_types - selector.reserved_types
      return if missing.empty?
      raise Ginseng::ConfigError,
        "song: quiet type '#{missing.join(', ')}' must be registered in /message/anniversary"
    end

    # 🔴 **前置きの type を記念日に登録させない。**⚠⚠ **記念日に予約された type は
    # 段 4 / 5（季節・無指定）から外れる**ので（→ `MessageSelector#rotating_types`）、
    # ⚠ **`song` を登録した瞬間に、その日以外は前置きを 1 本も引けなくなる。**
    #
    # 🔴 **朝挨拶（#17）より静かに壊れる。**⚠⚠ **あちらは原稿が引けなければ投稿その
    # ものが無くなる**が、⚠ **こちらは曲だけが出続ける** — **投稿は毎日出ているので、
    # 前置きが消えたことに誰も気づけない。**⚠⚠ **だから設定の側で止める。**
    #
    # ⚠ **`kind` ごとの type も同じ**（#293）— **登録すると、その `kind` の種類別の
    # 前置きだけが黙って消える。**
    def validate_type
      reserved = prefix_types & selector.reserved_types
      return if reserved.empty?
      raise Ginseng::ConfigError,
        "song: type '#{reserved.join(', ')}' must not be registered in /message/anniversary"
    end
  end
end
