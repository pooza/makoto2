module Makoto
  # 道具が使う cure-api の一覧（`/girls`・`/singers`・`/themes`・`/series`・→ `ChatTools`）。
  # ⚠ `ChatTools` から切り出した（v1.2.0 のリリース前レビューで `Metrics/ClassLength` に当たった）。
  # ⚠ `@lists` / `http` / `config` / `logger` / `backing_off?` / `GIRLS_TTL` / `BackingOff` は
  # 取り込む側のもの。
  #
  # 🔴 **道具 1 回で一覧を待つ合計は `/chat/lookup/timeout` まで**（#787）。`search_songs` は 3 つの一覧を順に引くので、
  # 1 つずつの上限だけだと、落ちてはいないが遅い cure-api に 3 倍待たされる（実況の窓では締め切りで返事を捨てる）。
  # ⚠ 使い切ったら、残りの一覧は引かずに答える（前に引けたものがあれば使う）。
  # 🔴 **ほかの一覧に待ちを使われて途中で切れた一覧には、失敗の印を付けない**（次の道具で引きに行く・v1.5.1 の
  # リリース前レビュー）。⚠ 上限の半分以上を待っても返らなければ、相手の不調とみなして印を付ける。
  module ChatCureLists
    private

    # 道具 1 回ぶんの待ちを数え始める（→ モジュールの冒頭）。
    def with_list_budget
      @list_deadline = monotonic + list_budget
      return yield
    ensure
      @list_deadline = nil
    end

    def list_budget
      return config['/chat/lookup/timeout'].to_i
    end

    # ⚠ 道具の外から引いたとき（締め切りなし）は、1 回ぶんの上限で待つ。
    def remaining_budget
      return list_budget unless @list_deadline
      return @list_deadline - monotonic
    end

    def monotonic
      return Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # cure-api の一覧（`girls` / `singers` / `themes` / `series`）。
    # ⚠ どれも変わるのは新番組・辞書の手入れのときだけなので、`GIRLS_TTL` 持つ。
    #
    # ⚠ **引けたときだけ覚える**（失敗を覚えると、不通が常駐の寿命ぶん続く → `CureApiService#singer_names`）。
    # ⚠ 引けなければ、前に引けた一覧があればそれを使う（🔴 **期限が切れた後の取り直しに落ちたときも** —
    # v1.2.0 のリリース前レビューの黄。古い一覧を捨てて「引けませんでした」を返していた）。
    def list(path)
      state = @lists[path] ||= {}
      return state[:records] if fresh?(state)
      budget = remaining_budget
      if backing_off?(state[:failed_at]) || !budget.positive?
        return state[:records] if state[:records]
        raise self.class::BackingOff, 'cure-api: backing off'
      end
      begin
        return fetch_list(path, state, budget)
      rescue => e
        raise unless state[:records]
        logger.warn(chat: 'tool', list: path, message: 'stale list',
          error_class: e.class.name, reason: list_reason(e))
        return state[:records]
      end
    end

    def fresh?(state)
      return false unless state[:records] && state[:at]
      return (Time.now - state[:at]) < self.class::GIRLS_TTL
    end

    def fetch_list(path, state, budget)
      url = config['/cure_api/url'].to_s
      raise Ginseng::ConfigError, '/cure_api/url is missing' if url.empty?
      records = get_list("#{url}/#{path}", path, budget).parsed_response
      unless records.is_a?(Array) && records.all?(Hash)
        raise Ginseng::GatewayError, "cure-api: unexpected /#{path}"
      end
      state[:at] = Time.now
      state[:failed_at] = nil
      return state[:records] = records
    rescue self.class::BackingOff
      raise
    rescue
      state[:failed_at] = Time.now
      raise
    end

    # 🔴 **実際の時間で締め切る。**`http.timeout` は socket の 1 回の待ちごとで、少しずつ流す相手には効かない。
    # ⚠ 例外のクラスは渡さず、外で包む（→ `ChatArticle#fetch`）。
    def get_list(url, path, budget)
      return Timeout.timeout(budget) {http.get(url)}
    rescue Timeout::Error
      message = "cure-api: deadline /#{path}"
      raise self.class::BackingOff, message if budget < (list_budget / 2.0)
      raise Ginseng::GatewayError, message
    end

    # ログに残す理由。⚠ こちらで文を決めた例外と cure-api の応答の誤りだけ（ほかの例外の文には何が入るか分からない）。
    def list_reason(error)
      return nil unless error.is_a?(Ginseng::GatewayError) || error.is_a?(self.class::BackingOff)
      return error.message
    end
  end
end
