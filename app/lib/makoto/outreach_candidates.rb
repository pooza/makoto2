module Makoto
  # 自分から話しかける候補の絞り込み（#779・設計は #739）。⚠ **LLM を呼ばない**（費用の歯止めの 1 段目）。
  # ⚠ **副作用なし** — 投稿も記録もしない。上限と選び方は門（#780）、話しかけるかの判断は LLM（#781）の役目。
  #
  # 🔴 **迷ったら落とす。**話しかけられていない場面なので、返事のとき以上に寄らない。
  #
  # - 🔴 **書き手はフォロワーだけ・サーバーは問わない**（2026-12-20・オーナー）。⚠ **ホームはフォロワーと一致しない**
  #   （MAKOTO がフォローしている人と、そのブースト・返信が流れる）ので、必ず一覧（`FollowerRoster`）で確かめる
  # - 🔴 **返事を止めている相手**（`chat block`・ペナルティ・返事の上限・会話を打ち切ったことのある人）と、
  #   「話しかけないで」と言った人（#782）は落とす → `stopped`
  # - 🔴 **`public` だけ** — ⚠⚠ フォローを返しているので**相手のフォロワー限定の投稿もホームに来る**。返すと、中身が
  #   「MAKOTO のフォロワー」という別の集合へ出る。⚠ 未収載は目立たせたくない投稿なので外す
  # - 🔴 **CW・センシティブ・添付・投票・引用・URL・他人へのメンションが付いたものは落とす**。
  #   ⚠ URL は時事の共有になりやすい
  # - 🔴 **本人が本文の中に書いたハッシュタグと、実況のタグ（`block_tags`）も落とす**（その場への割り込みになる）。
  #   🔴🔴 **最後の行にまとまったタグは数えない**（#784・2026-12-25 オーナー）— モロヘイヤが既定のタグと辞書のタグ（作品・人の
  #   名前）を最後の行に足すので、数えると、**歌やプリキュアの話をした投稿ほど落ちる**。⚠ 本人が最後の行に書いた企画の
  #   タグとは見分けられないので、そこは LLM が見る（`config/chat/outreach.md`）
  # - ⚠ ブースト・返信は落とす（人が話しているところへ差し込まない）
  # - 🔴 **実況の窓では、強い窓も弱い窓も落とす**（#172）。書かれた時刻と、いまの両方を見る。⚠ 投稿の直前には、
  #   話しかける側（#783）がもう一度見る
  #
  # ⚠ 手本は pooza/hadlar の `TeaseCandidates`（pooza/hadlar#35）。実況の窓と、タグを除いた字数で測るところが違う。
  class OutreachCandidates
    include Package

    # 落とした理由（`outreach preview` に出す）。⚠ 並びは判定の順。
    REASONS = [
      :own, :bot, :not_public, :reblog, :reply, :spoiler, :sensitive, :media, :poll,
      :quote, :mention, :tag, :url, :short, :long, :stale, :commentary,
      :stopped, :followers_unknown, :not_follower
    ].freeze

    URL_PATTERN = %r{https?://}i
    # ⚠ 語の途中の `#`（`C#` など）と、数字だけのもの（`#1`）はタグではない（Mastodon と同じ）。
    # ⚠ 中黒（`·` `・`）も Mastodon はタグの文字と認める。
    TAG_PATTERN = %r{(?<![[:word:]/])[#＃](?=[[:digit:]_]*[[:alpha:]])([[:word:]·・]+)}
    TAG_LINE_PATTERN = /\A[[:blank:]]*(?:[#＃][[:word:]·・]+[[:blank:]]*)+\z/
    LINK_PATTERN = %r{<a\s([^>]*)>(.*?)</a>}im
    # タグを含めた全文は、`max_length` の何倍までか。⚠ 字数はタグを除いて測るので、これが無いとタグをいくらでも並べられる。
    WHOLE_LENGTH_RATIO = 2

    # @param own_id [String] MAKOTO 自身のアカウント ID
    # @param followed_by [#call, nil] ID → フォロワーか（⚠ 引けなければ例外）。⚠ テストと CLI が差し替える
    # @param stopped [#call, nil] ID → 返事を止めている相手か。⚠ テストが差し替える
    # @param clock [#call, nil] ⚠ テストが差し替える
    def initialize(own_id:, followed_by: nil, stopped: nil, clock: nil)
      @own_id = own_id.to_s
      @followed_by = followed_by || ->(id) {FollowerRoster.instance.include_recent?(id)}
      @stopped = stopped || ->(id) {default_stopped?(id)}
      @clock = clock || -> {Time.now}
      @ignore_tags = tag_setting('ignore_tags')
      @block_tags = tag_setting('block_tags')
    end

    # @param statuses [Array<Hash>] ホームの投稿（Mastodon の status）
    # @return [Array<Hash>] 通ったもの（並びはそのまま）
    def select(statuses)
      return statuses.select {|status| reason(status).nil?}
    end

    # 落とす理由。⚠ **通るなら nil。**⚠ 安い判定（投稿の中身）から先に見て、一覧・DB は最後に引く。
    # @return [Symbol, nil]
    def reason(status)
      account = status['account'] || {}
      found = author_reason(account) || content_reason(status) || time_reason(status)
      return found || account_reason(account)
    end

    private

    def content_reason(status)
      return shape_reason(status) || attachment_reason(status) || text_reason(status)
    end

    # 書き手の形（一覧・DB を引かずに分かるもの）。
    def author_reason(account)
      return :own if account['id'].to_s == @own_id
      return :bot if account['bot']
      return nil
    end

    def shape_reason(status)
      return :not_public unless status['visibility'] == 'public'
      return :reblog if status['reblog']
      return :reply if status['in_reply_to_id'] || status['in_reply_to_account_id']
      return :spoiler unless status['spoiler_text'].to_s.strip.empty?
      return :sensitive if status['sensitive']
      return nil
    end

    def attachment_reason(status)
      return :media if Array(status['media_attachments']).any?
      return :poll if status['poll']
      return :quote if status['quote']
      return :mention if Array(status['mentions']).any?
      return :tag if tagged?(status)
      return nil
    end

    # 実況のタグが（どこかに）付いているか、本文の中にタグを書いているか。
    def tagged?(status)
      names = Array(status['tags']).map {|tag| tag['name'].to_s.downcase}
      return true if names.any? {|name| @block_tags.any? {|word| name.include?(word)}}
      written = body_of(status).scan(TAG_PATTERN).flatten.map(&:downcase)
      return (written - @ignore_tags).any?
    end

    # 本文から、最後にまとまったタグの行（と、その前の空行）を除いたもの。
    def body_of(status)
      lines = ChatThread.text_of(status).lines(chomp: true)
      lines.pop while lines.any? && (lines.last.strip.empty? || lines.last.match?(TAG_LINE_PATTERN))
      return lines.join("\n")
    end

    # ⚠ **字数はタグを除いて測る。**足されたタグの字数で、短い投稿が下限を越えてしまう。
    def text_reason(status)
      text = ChatThread.text_of(status)
      return :url if status['card'] || text.match?(URL_PATTERN) || linked?(status)
      length = body_of(status).gsub(TAG_PATTERN, '').strip.length
      return :short if length < setting('min_length')
      return :long if length > setting('max_length')
      return :long if text.length > setting('max_length') * WHOLE_LENGTH_RATIO
      return nil
    end

    # 本文のリンク（⚠ 文字に URL が出ていないもの・「記事はこちら」の類いを含む）。
    # ⚠ **タグ・メンションのリンクは数えない。**Mastodon は `class="mention"` を付けるが、🔴 **Misskey のタグには class が無い**ので、
    # リンクの文字が、その投稿のタグかも見る（v1.6.0 のリリース前レビュー — タグ付きの Misskey の投稿が、いつも落ちていた）。
    # ⚠ `#` で始まるだけでは足りない — 「#ニュース」という文字の、記事へのリンクを通してしまう（#852）。
    def linked?(status)
      names = Array(status['tags']).map {|tag| normalize_tag(tag['name'])}
      return status['content'].to_s.scan(LINK_PATTERN).any? do |attributes, inner|
        next false if attributes.match?(/class="[^"]*\bmention\b[^"]*"/i)
        label = inner.gsub(/<[^>]*>/, '').strip
        next false if label.start_with?('#', '＃') && names.include?(normalize_tag(label[1..]))
        attributes.match?(/href="#{URL_PATTERN.source}/i)
      end
    end

    # ⚠ サーバーはタグの名前をそろえて返す（全角・大文字）ので、本文の表記とは違いうる。
    def normalize_tag(name)
      return name.to_s.unicode_normalize(:nfkc).downcase
    end

    # ⚠ 書かれた時刻が読めなければ古いものとして落とす。
    def time_reason(status)
      now = @clock.call
      created = Time.parse(status['created_at'].to_s)
      return :stale if now - created > max_age
      return :commentary if CommentaryWindow.any_cover?(created, now)
      return nil
    rescue ArgumentError
      return :stale
    end

    def account_reason(account)
      id = account['id'].to_s
      return :stopped if @stopped.call(id)
      follower = follower_state(id)
      return :followers_unknown if follower.nil?
      return :not_follower unless follower
      return nil
    end

    # ⚠ **引けなければ nil**（フォロワーでない、とは答えない）。
    def follower_state(id)
      return @followed_by.call(id)
    rescue Ginseng::GatewayError, Ginseng::AuthError => e
      logger.warn(outreach: 'candidates', message: 'followers unknown', error_class: e.class.name)
      return nil
    end

    def max_age
      seconds = Fugit::Duration.parse(setting('max_age').to_s)&.to_sec
      return seconds if seconds&.positive?
      raise Ginseng::ConfigError, "outreach: bad candidate max_age '#{setting('max_age')}'"
    end

    # 🔴 **返事の上限に達している相手にも話しかけない** — 返事が LLM に届かないので、「話しかけないで」と頼めない
    # （pooza/hadlar#40）。
    def default_stopped?(id)
      @repository ||= ChatRepository.new
      return true if @repository.blocked(id) || @repository.opted_out(id)
      return true if @repository.closed_account?(id)
      gate = ChatGate.new(repository: @repository)
      now = @clock.call
      return gate.penalized?(id, now) || gate.over_quota?(id, now)
    end

    def tag_setting(key)
      return Array(setting(key)).map {|tag| tag.to_s.downcase}
    end

    def setting(key)
      return config["/chat/outreach/candidate/#{key}"]
    end
  end
end
