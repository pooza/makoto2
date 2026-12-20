module Makoto
  # 他の作品のプリキュアへの、真琴のひとことの感想（#762）。`ChatTools#lookup_precure` の結果に添える。
  #
  # 🔴 **正本は makoto-scripts の `chat/impressions.yaml`**（private）。⚠ このリポジトリは public なので、
  # 本文をここやテストに写さない。実機では makoto-scripts のチェックアウトから読む（`Ledger` と同じ）。
  # ⚠ **無ければ添えない**（手元・CI には makoto-scripts が無いことがある）。⚠ 書き換えたら常駐の再起動が要る。
  #
  # 🔴 **渡すのは 3 つだけ**: 感想（`text`）・訊かれたら話してよい事実（`if_asked`）・話すときの決まり（`note`）。
  # ⚠ 拠り所（`basis`）は書き手のための控えなので渡さない。
  #
  # 🔴 **読めなくても例外を上げない。**感想は添えものなので、原稿の書き損じで `lookup_precure` ごと止めない
  # （ログと Sentry には残す）。
  class Impressions
    include Package

    def initialize(path = nil)
      @path = path
    end

    # ⚠ **設定は任意**（`optional_config`）。キーが無ければ nil で、感想は添えない。
    def path
      return @path if @path
      value = optional_config('/chat/impressions/path')
      return nil if value.to_s.empty?
      @path = File.expand_path(value.to_s, Environment.dir)
      return @path
    end

    # @param key [String] cure-api の `girl_name`
    # @return [Hash, nil] ⚠ 無い項目はキーごと付けない
    def find(key)
      entry = entries[key.to_s]
      return nil unless entry.is_a?(Hash)
      found = {
        impression: text_of(entry['text']),
        if_asked: Array(entry['if_asked']).filter_map {|value| text_of(value)},
        note: text_of(entry['note']),
      }
      found = found.reject {|_, value| value.nil? || value.empty?}
      return found.empty? ? nil : found
    end

    private

    def entries
      return @entries ||= load_entries
    end

    def load_entries
      return {} unless path && File.file?(path)
      loaded = YAML.safe_load_file(path)
      raise Ginseng::ConfigError, 'impressions: not a mapping' unless loaded.is_a?(Hash)
      return loaded
    rescue => e
      # ⚠ 例外の文は原稿の断片を含みうるので、ログに出さない。
      logger.warn(chat: 'impressions', message: 'unreadable', error_class: e.class.name)
      report_error(e, chat: 'impressions')
      return {}
    end

    def text_of(value)
      value = value.to_s.strip
      return value.empty? ? nil : value
    end
  end
end
