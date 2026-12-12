module Makoto
  # 歌手辞書（cure-api の `/singers`）に当たらない名義を、曲データから抜き出す（#565）。→ `makoto track singers`
  #
  # 月 1 回の曲データの収集（#294）で反映するときに回し、プリキュア歌手として辞書へ載せるものを選ぶ材料にする。
  # 🔴 **選んで載せるのは人**（最初の何回かはオーナーに一覧を見せる・2026-11-17）。ここは一覧を出すだけ。
  #
  # ## 分け方
  #
  # | 分類 | 当てはまるもの | 例 |
  # | --- | --- | --- |
  # | `title` | 作品名（「プリキュア」を含む・「映画」で始まる） | `ひろがるスカイ!プリキュア` |
  # | `character` | キャラクター名義（括弧の注記つき・cure-api の `/girls` の名前） | `キュアミラクル(CV:高橋李依)` / `つぼみ` |
  # | `reviewed` | 🔴 **「載せない」と判断済みの名前**（`seed/singer_reviewed.yaml`） | `歌っちゃ王` |
  # | `candidate` | それ以外（まだ判断していない名前） | 新しいプリキュア歌手 |
  #
  # 🔴 **月 1 回、同じ名前をもう一度判断しないために、判断済みの表を持つ**（#565・2026-12-07）。⚠ 表に書いた名前が
  # 曲データに出てこなくなったら `unused_reviewed` に出す（表から消してよい合図）。
  #
  # ⚠⚠ **名義を割るのは、この一覧のためだけ**（人が読む候補）。数える側（`CureApiService#credit_count`）は割らない
  # 約束のまま（#157）。⚠ **括弧の中は割らず、辞書の名前も消さない**（`剣崎真琴(CV:宮本佳那子)` を 1 つのまま残す）。
  # ⚠ コーラス区画は先に落とす（`OwnCredit::CHORUS`）。
  class SingerCandidates
    include Package

    Candidate = Data.define(:name, :kind, :count, :example)

    BRACKET = /[(（\[「『〈][^)）\]」』〉]*[)）\]」』〉]/
    ONLY_BRACKETS = /\A(?:#{BRACKET})+\z/
    # ⚠ `with` / `feat` の前後は `\b` にしない（正規化で空白が詰まり、`withヤング` の境目を `\b` は見ない・#727）。
    SEPARATOR = %r{[,、&＆/／・･〜~]|(?<![a-z])with(?![a-z])|(?<![a-z])feat(?![a-z])\.?}i
    TITLE = /プリキュア|ぷりきゅあ|\A映画/i
    # 分類と、一覧の見出し（表示の順）。⚠ 分類を足すときはここだけ（`track singers` もここを読む・#742）。
    LABELS = {
      'candidate' => '候補（まだ判断していない名前）',
      'reviewed' => '判断済み（辞書に載せない・seed/singer_reviewed.yaml）',
      'character' => 'キャラクター名義',
      'title' => '作品名',
    }.freeze
    KINDS = LABELS.keys.freeze
    REVIEWED = 'singer_reviewed.yaml'.freeze

    # @param tracks [TrackRepository, nil] ⚠ テストが差し替える
    # @param singers [Array<String>, nil] 歌手辞書の名前（正規化済み）。⚠ テストが差し替える
    # @param girls [Array<Hash>, nil] cure-api の `/girls`。⚠ テストが差し替える
    # @param dir [String, nil] 判断済みの表の置き場（既定は `/track/dir`）。⚠ テストが差し替える
    def initialize(tracks: nil, singers: nil, girls: nil, dir: nil)
      @tracks = tracks
      @singers = singers
      @girls = girls
      @dir = dir
    end

    # 判断済みの表に書いたのに、曲データに出てこない名前（表から消してよい）。⚠ `exec` の後に見る。
    #
    # @return [Array<String>]
    def unused_reviewed
      return [] unless @found
      return reviewed.keys - @found.keys
    end

    # `/girls` が引けたか。🔴 **引けなければ、キャラクター名義の一部（`つぼみ` など）が候補に混ざる**ので、一覧の
    # 先頭で言う（#742）。⚠ 一覧を作った後に見る。
    def girls_available?
      girls
      return !@girls_unavailable
    end

    # @return [Array<Candidate>] 分類ごと（候補 → キャラクター名義 → 作品名）・曲数の多い順
    def exec
      found = {}
      counted = Set.new
      songs.each do |row|
        names_of(row[:artist_name]).each do |name|
          # ⚠ 同じ名前の同じ曲は 1 回（同じ名義に 2 度書かれた名前・名義の書き方違い・#727）。
          next unless counted.add?([name, row[:dedupe_key]])
          found[name] ||= {count: 0, example: row[:name]}
          found[name][:count] += 1
        end
      end
      @found = found
      candidates = found.map {|name, entry| Candidate.new(name:, kind: kind_of(name), **entry)}
      return candidates.sort_by {|item| [KINDS.index(item.kind), -item.count, item.name]}
    end

    # 名義のうち、辞書に当たらない名前。
    def names_of(artist)
      # ⚠ 括弧は私用領域の印に置き換えておく（`String#strip` は NUL も落とすので NUL にしない）。
      brackets = []
      text = CureApiService.normalize(artist).gsub(OwnCredit::CHORUS, '').gsub(BRACKET) do |found|
        brackets.push(found)
        "\uE000#{brackets.size - 1}\uE001"
      end
      dictionary.each {|name| text = text.gsub(name, ' ') if text.include?(name)}
      return text.split(SEPARATOR).filter_map do |part|
        part = part.strip.gsub(/\uE000(\d+)\uE001/) {brackets[Regexp.last_match(1).to_i]}
        # ⚠ 辞書の名前の後ろに残った括弧（構成員の注記・空の括弧）だけの欠片は捨てる。
        next if part.empty? || part.match?(ONLY_BRACKETS)
        part
      end
    end

    def kind_of(name)
      return 'reviewed' if reviewed.key?(name)
      return 'title' if name.match?(TITLE) && !name.match?(BRACKET)
      return 'character' if name.match?(BRACKET) || girl_names.include?(name)
      return 'candidate'
    end

    # 判断済みの名前（正規化済み → 理由）。⚠ 表は無くてもよい。🔴 **壊れていれば止める**（黙って全部を候補に戻さない）。
    #
    # @return [Hash{String => String}]
    def reviewed
      return @reviewed ||= load_reviewed
    end

    private

    def reviewed_path
      return File.join(@dir || File.join(Environment.dir, config['/track/dir']), REVIEWED)
    end

    def load_reviewed
      return {} unless File.exist?(reviewed_path)
      groups = Array(YAML.safe_load_file(reviewed_path, permitted_classes: [Date]))
      return groups.each_with_object({}) {|group, names| add_reviewed(names, group)}
    rescue Psych::Exception => e
      raise Ginseng::ValidateError, "#{REVIEWED}: YAML を読めません: #{error_message(e)}"
    end

    def valid_group?(group)
      return false unless group.is_a?(Hash) && group['reason'].to_s.present?
      return group['names'].is_a?(Array) && group['names'].any?
    end

    def add_reviewed(names, group)
      unless valid_group?(group)
        raise Ginseng::ValidateError, "#{REVIEWED}: reason と names（空でない列）が要ります（#{group.inspect}）"
      end
      group['names'].each do |name|
        # ⚠ `- WithVocal:` は YAML では Hash になる（引用符で囲む）。
        unless name.is_a?(String)
          raise Ginseng::ValidateError,
            "#{REVIEWED}: 名前は文字列で書きます（#{name.inspect}）"
        end
        key = CureApiService.normalize(name)
        raise Ginseng::ValidateError, "#{REVIEWED}: 空の名前があります" if key.empty?
        raise Ginseng::ValidateError, "#{REVIEWED}: #{name} が 2 度書かれています" if names.key?(key)
        names[key] = group['reason']
      end
    end

    # 歌の曲を、同じ名義の同じ曲は 1 回に数える（盤違いで水増ししない）。
    def songs
      rows = tracks.dataset.where(kind: ChatTools::SONG_KINDS)
      rows = rows.select(:name, :artist_name, :dedupe_key).all
      return rows.uniq {|row| [row[:artist_name], row[:dedupe_key]]}
    end

    # ⚠ **長い名前から消す**（`キュア・カルテット` を構成員より先に・→ `CureApiService#credit_count`）。
    # 🔴 **辞書が空なら止める**（全員が「候補」に出て、月 1 回の一覧が黙って誤る・#742）。
    def dictionary
      return @dictionary if @dictionary
      names = @singers || CureApiService.new.singer_names
      raise Ginseng::GatewayError, 'singers: dictionary is empty' if names.empty?
      return @dictionary = names.sort_by {|name| [-name.size, name]}
    end

    # プリキュアの名前・変身前の名前・下の名前（`花咲 つぼみ` の `つぼみ`）。
    # ⚠ 引けなければ空（分け方が粗くなる → `girls_available?`）。
    def girl_names
      return @girl_names if @girl_names
      names = girls.flat_map do |girl|
        human = girl['human_name'].to_s
        [girl['precure_name'], human, human.split(/[[:space:]]+/).last]
      end
      return @girl_names = names.map {|name| CureApiService.normalize(name)}.reject(&:empty?).to_set
    end

    # ⚠ **設定は fail-open の外で読む**（URL が無いのは設定の誤りで、黙って粗くしない・#742）。
    # ⚠ 一度きりの CLI なので、`ChatCureLists`（常駐の TTL と backoff つき）は使わない。
    def girls
      return @girls if @girls
      url = config['/cure_api/url'].to_s
      raise Ginseng::ConfigError, '/cure_api/url is missing' if url.empty?
      return @girls = fetch_girls(url)
    end

    def fetch_girls(url)
      records = HTTP.new.get("#{url}/girls").parsed_response
      unless records.is_a?(Array) && records.all?(Hash)
        raise Ginseng::GatewayError, 'cure-api: unexpected /girls'
      end
      return records
    rescue => e
      logger.warn(singers: 'candidates', message: 'girls unavailable', error_class: e.class.name)
      @girls_unavailable = true
      return []
    end

    def tracks
      return @tracks ||= TrackRepository.new
    end
  end
end
