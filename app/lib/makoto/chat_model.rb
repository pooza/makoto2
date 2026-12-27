require 'anthropic'

module Makoto
  # チャットボットの返事を LLM に作らせる口（#18）。⚠ **呼ぶかどうかは決めない**（→ `ChatGate`）。
  # ⚠ **投稿もしない** — 返事の本文と悪戯の印を返すだけ。
  #
  # ## 🔴 返事と印を 1 回の呼び出しで受ける（2026-11-08・オーナー）
  #
  # structured outputs で `{reply, marks}` を返させる。⚠⚠ **印のために呼び出しを増やさない**（#510）。
  # ⚠ 形の指示は `config/chat/reply_format.md`、人柄の指示は `config/chat/persona.md`。
  # 🔴 **評価の道具（`tools/persona_eval/run.py`）も同じ 2 つを読む** — 本番と評価で指示書をずらさない。
  #
  # ## 🔴 失敗したら黙る（2026-11-08・オーナー）
  #
  # API の失敗・時間切れ・拒否（`stop_reason: :refusal`）・上限での打ち切り・読めない JSON は、
  # **どれも `nil` を返す**（呼び出し側は何も投稿しない）。⚠ ログと Sentry には残す。
  # ⚠⚠ **例外を上げない** — 受信の口（`MentionListener`）を止めない。
  # ⚠ **空の返事（`reply: ""`）は失敗ではない** —「返事をしない」を選んだ結果（#510）。`Reply#silent?` で見る。
  #
  # ⚠ **サーバー側のフォールバック（`fallbacks`）は付けない。**拒否されたら別のモデルが真琴として答える
  # 形になり、「全機能で同じモデル」（docs「LLM プロバイダとモデル」）と「失敗したら黙る」の両方に反する。
  #
  # ## 🔴 指示書をキャッシュする（2026-11-08・オーナー）
  #
  # 入力の大半（約 5,700 / 6,000 トークン）は誰へも同じ指示書なので、**最後の指示書の塊に印を付ける**
  # （`/chat/model/cache_ttl`）。⚠⚠ **印は会話の末尾に置かない** — 相手ごとに違う部分まで書き込んで、
  # 別の相手が読めなくなる。⚠ **指示書に時刻や相手の名前を混ぜない**（混ぜた所から先は毎回書き直し）。
  # ⚠ 効いているかはログの `cache_read` / `cache_write` で見る（指示書が短すぎると黙って効かない）。
  #
  # ## 🔴 曲とプリキュアは道具で引く（#623・2026-11-13）
  #
  # 道具（→ `ChatTools`）を持たせ、要るときだけモデルに呼ばせる。呼ばれたら引いて結果を返し、もう一度呼ぶ。
  # ⚠ **往復は `/chat/tools/max_rounds` まで。**最後の回は `tool_choice: none` で答えさせる（道具を呼び続けて
  # 返事が出ない形を作らない）。⚠ 道具を使わない会話は 1 回のまま（費用も変わらない）。
  # ⚠ **道具の定義は指示書より前に並ぶ**（キャッシュの順は tools → system）ので、毎回同じものを渡す。
  # ⚠ 使用量は往復ぶんを足して 1 つにする（ログと見積もりは 1 応答で 1 行）。
  #
  # ⚠⚠ **相手の本文も返事の本文もログに出さない**（長さと印と使用量だけ）。
  class ChatModel
    include Package
    include ChatUsage

    # 印（悪戯の 3 つ・#510 と、「話しかけないで」の頼み・#782）。⚠ `config/chat/reply_format.md` の一覧と揃える。
    MARKS = ['provoke', 'backstage', 'impersonate', 'leave_alone'].freeze

    SCHEMA = {
      type: 'object',
      properties: {
        reply: {type: 'string'},
        marks: {type: 'array', items: {type: 'string', enum: MARKS}},
      },
      required: ['reply', 'marks'],
      additionalProperties: false,
    }.freeze

    PROMPT_FILES = ['config/chat/persona.md', 'config/chat/reply_format.md'].freeze
    # 🔴 **自分から話しかける場面の指示書**（#781 → `#reach_out`）。⚠⚠ **いちばん最後の塊として足す** — 返事と共通の塊・
    # 道具・モデル・出力の形を変えないので、返事とキャッシュを分け合える（変えると毎回書き込みの値になる）。
    OUTREACH_FILE = 'config/chat/outreach.md'.freeze

    Reply = Data.define(:text, :marks, :usage) do
      # 「返事をしない」を選んだ（空の返事）。⚠ 失敗ではない。
      def silent?
        return text.strip.empty?
      end
    end

    # @param client [Anthropic::Client, nil] ⚠ テストが差し替える
    # @param ledger [Ledger, nil] ⚠ テストが差し替える（手元に makoto-scripts があると結果が変わるため）
    # @param tools [ChatTools, nil] ⚠ テストが差し替える
    # @param memory [ChatMemory, nil] ⚠ テストが差し替える
    # @param song_facts [ChatSongFacts, nil] ⚠ テストが差し替える
    def initialize(client: nil, ledger: nil, tools: nil, memory: nil, song_facts: nil)
      @record = true
      @client = client
      @ledger = ledger
      @tools = tools
      @memory = memory
      @song_facts = song_facts
    end

    # 痕跡に書かない（`chat try` の CLI・#640 / #701）。⚠⚠ **常駐だけが書く**（キーの失効・記憶の不調を、CLI が
    # 書いたり消したりしていた）。
    def quiet!
      @record = false
      return self
    end

    # API キーが置いてあるか。⚠ **無ければチャットボットは動かない**（受信は続く）。
    def self.enabled?
      config = Config.instance
      return false unless config.key?('/anthropic/api_key')
      # ⚠ `api_key:` と値だけ消しても「キー無し」（`[]` は例外を上げ、常駐ごと起き上がらなかった・#839）。
      return false if config.blank_value?('/anthropic/api_key')
      return !config['/anthropic/api_key'].to_s.strip.empty?
    end

    # @param messages [Array<Hash>] `{role:, content:}` の並び。⚠ **最後は相手の投稿（`user`）**
    # @param scene [Hash, nil] 最後に足す、場面の指示書の塊（→ `#reach_out`）
    # @return [Reply, nil] ⚠ **失敗したら nil**（→ クラスの冒頭）
    def respond(messages, scene: nil)
      # ⚠ 1 回の返事の中（道具の往復）では同じものを渡す。
      system = system_blocks + memory_blocks + song_blocks(messages) + [scene].compact
      @usage = {}
      reply = converse(messages.dup, system)
      Heartbeat.clear_chat_failures if @record
      return reply
    rescue Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError => e
      # 🔴 **キーの期限切れ・取り消し**（→ `HeartbeatChat`）。⚠ 再試行しても直らないので、痕跡に残して黙る。
      Heartbeat.record_chat_auth_failure if @record
      logger.error(chat: 'model', message: 'api key is not valid', status: e.status,
        error_class: e.class.name)
      report_error(e, chat: 'model')
      return nil
    rescue Anthropic::Errors::APIError => e
      # 🔴 **続けて落ちていることを痕跡に残す**（#611 → `HeartbeatChat`）。
      Heartbeat.record_chat_failure if @record
      # 🔴 **往復の途中で落ちても、それまでに使ったぶんを残す**（#680 の B2）— 請求額との突き合わせがずれる。
      spent = @usage.to_h.empty? ? {} : {**@usage, cost: cost(@usage)}
      logger.error(chat: 'model', message: 'request failed', error_class: e.class.name,
        status: e.respond_to?(:status) ? e.status : nil, **spent, error: e)
      report_error(e, chat: 'model')
      return nil
    end

    # 目に留まった投稿に、こちらから一言かけるか（#781）。⚠ **空の返事 ＝ 話しかけない。**⚠ 失敗したら nil（`#respond` と同じ）。
    # 🔴 **印は捨てる** — 相手は話しかけていないので、ひとりごとの中身でペナルティを付けない。
    # @param text [String] 相手の投稿の平文
    # @return [Reply, nil]
    def reach_out(text)
      reply = respond([{role: 'user', content: "〔フォロワーの投稿〕\n#{text}"}], scene: outreach_block)
      return reply&.with(marks: [])
    end

    # @param system [Array<Hash>] 指示書・台帳と、その後ろの記憶など（→ `#respond`）。⚠ 前の返事のものを持ち越さない
    #   （#680 の緑 — 隠れた引数にしていたので、単独で呼ぶと前回の「いま」が残った）
    # @param last [Boolean] 道具を呼べる最後の回を過ぎた（`tool_choice: none` で答えさせる）
    def params(messages, system: system_blocks, last: false)
      params = {
        model: setting('name'),
        max_tokens: setting('max_tokens'),
        system_: system,
        output_config: {
          effort: setting('effort'),
          format: {type: :json_schema, schema: SCHEMA},
        },
        messages: messages,
      }
      return params unless tools_enabled?
      params[:tools] = ChatTools.definitions
      params[:tool_choice] = {type: :none} if last
      return params
    end

    # ⚠ **起動時に一度だけ読む**（書き換えたら再起動）。⚠ HTML のコメントは渡さない（書き手向けの注記）。
    # 🔴 **最後の塊にキャッシュの印を付ける**（→ クラスの冒頭）。
    def system_blocks
      return @system_blocks if @system_blocks
      blocks = PROMPT_FILES.map {|path| prompt_block(path)}
      # 🔴 **足した設定の台帳を本人の記憶として渡す**（#526）。⚠ 無ければ渡さない（→ `Ledger`）。
      ledger = (@ledger || Ledger.new).to_prompt
      blocks.push({type: 'text', text: ledger}) if ledger
      blocks.last[:cache_control] = cache_control
      @system_blocks = blocks
      return @system_blocks
    end

    private

    def prompt_block(path)
      text = File.read(File.join(Environment.dir, path))
      return {type: 'text', text: text.gsub(/<!--.*?-->\s*/m, '').strip}
    end

    # ⚠ **起動時に一度だけ読む**（書き換えたら再起動）。⚠ **キャッシュの印を付けない**（→ `OUTREACH_FILE`）。
    def outreach_block
      return @outreach_block ||= prompt_block(OUTREACH_FILE)
    end

    # 道具を呼ばれたら引いて返し、もう一度呼ぶ（→ クラスの冒頭）。
    def converse(messages, system)
      usage = {}
      max_rounds.succ.times do |round|
        last = round >= max_rounds
        response = client.messages.create(**params(messages, system:, last:), request_options:)
        usage = @usage = add_usage(usage, usage_of(response))
        return parse(response, usage) unless response.stop_reason == :tool_use && !last
        # ⚠⚠ **ブロックはそのまま返す**（`to_h` は SDK の属性名 `caller_` で送って 400 になる・2026-11-13）。
        messages.push({role: 'assistant', content: response.content})
        messages.push({role: 'user', content: run_tools(response)})
      end
    end

    # 🔴 **いまと最近の自分の投稿は、キャッシュの印より後ろに足す**（#624 / #652 → `ChatMemory`）。
    # ⚠ 1 回の返事の中（道具の往復）では同じものを使う。
    def memory_blocks
      return [] unless config.on?('/chat/memory/enabled')
      return [{type: 'text', text: memory.to_prompt}]
    end

    def memory
      return @memory ||= ChatMemory.new(news:, record: @record)
    end

    # 🔴 **見出し（記憶）と `read_news`（道具）は同じ `ChatNews` を見る**（別々に持つと、見出しは見えているのに
    # 道具の側が引けず「見当たらない」と答えうる・v1.2.0 のリリース前レビューの黄）。
    def news
      return @news ||= ChatNews.new
    end

    # 🔴 **会話に出てきた曲の名義を、曲データで引いて渡す**（#668 → `ChatSongFacts`）。⚠ 引けたときだけ・
    # キャッシュの印より後ろ（会話ごとに変わる）。
    def song_blocks(messages)
      text = song_facts.to_prompt(messages)
      return text ? [{type: 'text', text: text}] : []
    end

    def song_facts
      return @song_facts ||= ChatSongFacts.new
    end

    def tools_enabled?
      return config.on?('/chat/tools/enabled')
    end

    def max_rounds
      return tools_enabled? ? config['/chat/tools/max_rounds'].to_i : 0
    end

    # ⚠ **呼ばれた道具の結果は、1 つの user のメッセージにまとめて返す**（分けると並べて呼ばなくなる）。
    def run_tools(response)
      return response.content.select {|block| block.type == :tool_use}.map do |block|
        result = tools.call(block.name, block.input.to_h.transform_keys(&:to_s))
        # ⚠ 欄の名前は `error` にしない — `rehearsal report` が `error` の真の行を赤に数える（1.1 のリリース前レビュー）。
        logger.info(chat: 'tool', tool: block.name, count: result.count, failed: result.error?)
        {
          type: 'tool_result',
          tool_use_id: block.id,
          content: result.content,
          is_error: result.error?,
        }
      end
    end

    def tools
      return @tools ||= ChatTools.new(news:)
    end

    def cache_control
      ttl = setting('cache_ttl').to_s
      raise Ginseng::ConfigError, "chat: bad cache ttl '#{ttl}'" unless ['5m', '1h'].include?(ttl)
      return {type: 'ephemeral', ttl: ttl}
    end

    def client
      @client ||= Anthropic::Client.new(
        api_key: config['/anthropic/api_key'],
        timeout: duration(setting('timeout')),
        max_retries: setting('max_retries'),
      )
      return @client
    end

    # 🔴 **ワークスペースに紐づいていないキーは、使うワークスペースをヘッダーで名指しする**
    # （無いと 400「This API key is not scoped to a workspace」・2026-10-20 に評価の道具で踏んだ）。
    def request_options
      return {} if config.blank_value?('/anthropic/workspace_id')
      workspace = optional_config('/anthropic/workspace_id')
      return {} if workspace.to_s.empty?
      return {extra_headers: {'anthropic-workspace-id' => workspace.to_s}}
    end

    def parse(response, usage = usage_of(response))
      unless response.stop_reason == :end_turn
        return failed(response, usage, message: "stopped: #{response.stop_reason}")
      end
      body = response.content.find {|block| block.type == :text}&.text
      data = JSON.parse(body.to_s)
      reply = Reply.new(text: data['reply'].to_s, marks: marks_of(data), usage: usage)
      logger.info(chat: 'model', length: reply.text.length, marks: reply.marks, **usage,
        cost: cost(usage))
      return reply
    rescue JSON::ParserError, NoMethodError => e
      # ⚠⚠ **例外の文を渡さない** — `JSON::ParserError` は入力の抜粋（返事の本文）を含む。
      return failed(response, usage, message: 'unreadable reply', error_class: e.class.name)
    end

    # 🔴 **大文字小文字を区別しない**（v1.6.0 のリリース前レビュー）。⚠ Opus 5.5 以前は、enum の値でも大文字小文字を保証しない
    # （公式の Structured outputs の docs）。区別すると、印が黙って消える。⚠ 知らない値は捨てて、数だけログに残す。
    def marks_of(data)
      marks = Array(data['marks']).map {|mark| mark.to_s.downcase}.uniq
      unknown = marks - MARKS
      logger.warn(chat: 'model', message: 'unknown marks', count: unknown.size) if unknown.any?
      return marks & MARKS
    end

    def failed(response, usage, **fields)
      category = response.stop_details&.category if response.stop_reason == :refusal
      logger.warn(chat: 'model', **fields, category: category, **usage.to_h, cost: cost(usage.to_h))
      report_error(Ginseng::GatewayError.new("chat model: #{fields[:message]}"), chat: 'model')
      return nil
    end

    def setting(key)
      return config["/chat/model/#{key}"]
    end

    def duration(value)
      seconds = Fugit::Duration.parse(value.to_s)&.to_sec
      raise Ginseng::ConfigError, "chat: bad model timeout '#{value}'" unless seconds&.positive?
      return seconds
    end
  end
end
