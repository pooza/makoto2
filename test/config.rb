require 'json-schema'

module Makoto
  class ConfigTest < TestCase
    # ⚠ **鍵は userinfo のユーザ名側だけに入る**（URL のマスクに当たらない形）。
    SECRET = 'PUBLICKEYSECRET'.freeze

    def test_version
      assert_match(/^\d+\.\d+\.\d+$/, Package.version)
      assert_equal("makoto2 #{Package.version}", Package.full_name)
    end

    def test_schema
      assert_empty(config.errors)
    end

    # 🔴 **期間の書き損じを検査で拾う**（#612）。⚠ 実際の設定は通る。
    def test_duration_errors
      assert_empty(config.duration_errors)

      broken = ['30x', '', '0s', '-5m', nil]
      valid = (Config::DURATION_KEYS + Config::DURATION_LIST_KEYS).to_h {|key| [key, config[key]]}
      Config::DURATION_KEYS.each do |key|
        broken.each do |value|
          errors = config.duration_errors(valid.merge(key => value))

          assert_equal(1, errors.size, "#{key} = #{value.inspect}")
          assert_match(key, errors.first)
        end
      end
    end

    # 🔴 **値の空のスイッチは「閉じている」**（#839）。⚠ キーそのものが無ければ例外（パスの書き間違いを隠さない）。
    def test_on
      config['/chat/enabled'] = true

      assert_true(config.on?('/chat/enabled'))
      [nil, false, 'true', 1].each do |value|
        config['/chat/enabled'] = value

        assert_false(config.on?('/chat/enabled'), value.inspect)
      end
      assert_raise(Ginseng::ConfigError) {config.on?('/chat/enabeld')}
    end

    # ⚠ 空の値は schema の検査が言う（黙って閉じない）。
    def test_a_blank_switch_is_reported
      raw = {'application' => config.raw['application'].deep_dup}
      raw['application']['chat']['outreach']['enabled'] = nil
      errors = JSON::Validator.fully_validate(config.schema, raw['application'])

      assert_equal(1, errors.count {|message| message.include?('#/chat/outreach/enabled')})
    end

    # 🔴 **値が空でも、検査そのものは落ちない**（#839）。⚠⚠ 本物の設定で試す — 上流の `[]` は空の値で例外を上げるが、
    # ふつうの Hash は nil を返すので、差し替えた値だけでは見つからなかった。
    def test_blank_durations_are_reported_not_raised
      (Config::DURATION_KEYS + Config::DURATION_LIST_KEYS).each do |key|
        kept = config[key]
        config[key] = nil

        assert_equal(1, config.duration_errors.count {|message| message.start_with?("#{key}:")}, key)
        assert_kind_of(Array, config.relation_errors)
        config[key] = kept
      end
    end

    # 🔴 **値どうしの食い違いも検査で拾う**（#839）。⚠ 実際の設定は通る。
    def test_relation_errors
      assert_empty(config.relation_errors)
      base = {
        '/chat/outreach/interval' => '10m',
        '/chat/outreach/candidate/max_age' => '15m',
        '/chat/outreach/candidate/min_length' => 8,
        '/chat/outreach/candidate/max_length' => 300,
      }

      assert_empty(config.relation_errors(base))
      assert_empty(config.relation_errors({}))
      assert_empty(config.relation_errors(base.merge('/chat/outreach/interval' => '10x')))
      assert_match(/interval/, config.relation_errors(base.merge('/chat/outreach/interval' => '1h')).first)
      assert_match(/min_length/, config.relation_errors(base.merge('/chat/outreach/candidate/min_length' => 301)).first)
    end

    # 期間の形の値なのに `DURATION_KEYS` に入れないもの（理由つき）。
    DURATION_EXEMPT = {
      # 枠の間隔は `Timetable` が自前で読んで確かめる（`parse_interval`）。
      %r{/timetable/interval\z} => 'Timetable',
      # `5m` か `1h` だけの選択肢（期間として足し引きしない・単価の鍵にもなる）。
      %r{\A/chat/model/cache_ttl\z} => 'enum',
    }.freeze

    # 🔴 **期間の形の値は、`DURATION_KEYS` に入っているか、外す理由がある**（足し忘れは #612 と v1.2.0 で 2 回・#701）。
    # ⚠ schema は `type: string` しか見ないので、`config/application.yaml` の値の形で拾う。
    def test_duration_keys_cover_the_defaults
      defaults = flatten(YAML.load_file(File.join(Environment.dir, 'config/application.yaml')))
      missing = defaults.filter_map do |key, value|
        next unless value.is_a?(String) && value.match?(/\A\d+(?:\.\d+)?\s*(?:ms|s|m|h|d|w)\z/)
        next if Config::DURATION_KEYS.include?(key)
        next if DURATION_EXEMPT.keys.any? {|pattern| key.match?(pattern)}
        key
      end

      assert_empty(missing)
    end

    def flatten(hash, prefix = '')
      return hash.flat_map do |key, value|
        path = "#{prefix}/#{key}"
        value.is_a?(Hash) ? flatten(value, path) : [[path, value]]
      end
    end

    def test_duration_list_errors
      key = Config::DURATION_LIST_KEYS.first

      assert_empty(config.duration_errors({key => ['1d', '3d']}))
      assert_equal(1, config.duration_errors({key => ['1d', 'x', '7d']}).size)
      assert_match("#{key}[1]", config.duration_errors({key => ['1d', 'x']}).first)
      assert_equal(1, config.duration_errors({key => []}).size)
      assert_equal(1, config.duration_errors({key => '1d'}).size)
    end

    # 🔴 **`rake config:lint` が期間の書き損じで落ちる**（#612・Codex の P2）。
    def test_lint_task_rejects_a_broken_duration
      require 'rake'
      load File.join(Environment.dir, 'app/task/config.rb') unless Rake::Task.task_defined?('config:lint')
      config['/chat/model/timeout'] = '30x'
      config.instance_variable_set(:@validation_errors, nil)
      task = Rake::Task['config:lint']
      task.reenable
      out = $stdout
      $stdout = StringIO.new
      error = assert_raise(SystemExit) {task.invoke}

      assert_equal(1, error.status)
      assert_match('/chat/model/timeout', $stdout.string)
    ensure
      $stdout = out
    end

    # ⚠ 無いキーは見ない（必須かどうかは schema の役目）。
    def test_duration_errors_skip_missing_keys
      assert_empty(config.duration_errors({}))
    end

    # ⚠ 「スキーマが通ったのに投稿の瞬間に落ちる」を防ぐ正テスト。`/mastodon/url` と
    # `/mastodon/token` が無い設定を、実際に `rake config:lint` が弾くことを見る。
    def test_schema_rejects_mastodon_without_credentials
      schema = YAML.load_file(File.join(Makoto.dir, 'config/schema/base.yaml'))
      payload = config.merged_raw.deep_dup
      payload['mastodon'] = {'acct' => 'makoto'}

      assert_not_empty(JSON::Validator.fully_validate(schema, payload))
    end

    # `format: uri` は相対参照も許すので、HTTP(S) の typo を実際に弾くことを見る。
    def test_schema_rejects_invalid_service_url_schemes
      schema = YAML.load_file(File.join(Makoto.dir, 'config/schema/base.yaml'))
      application = YAML.load_file(File.join(Makoto.dir, 'config/application.yaml'))
      local = YAML.load_file(File.join(Makoto.dir, 'config/local_sample.yaml'))
      valid_payload = Hash.deep_merge(application, local)

      ['cure_api', 'mastodon', 'package'].each do |section|
        payload = valid_payload.deep_dup
        payload[section]['url'] = 'htps://example.invalid'

        assert_not_empty(
          JSON::Validator.fully_validate(schema, payload),
          "#{section}.url accepted an invalid HTTP(S) scheme",
        )
      end
    end

    # 🔴 **`kind` ごとの前置きの type は空でない文字列だけ**（#293・Codex の P2）。
    # ⚠⚠ **配列や空を書くと、種類別の前置きが黙って 1 本も使われない**（`to_s` で
    # 存在しない type になる）ので、**`rake config:lint` で弾く。**
    def test_schema_rejects_a_malformed_kind_type
      schema = YAML.load_file(File.join(Makoto.dir, 'config/schema/base.yaml'))
      valid = config.merged_raw.deep_dup

      assert_empty(JSON::Validator.fully_validate(schema, valid))
      [['song_vocal'], '', 3].each do |value|
        payload = valid.deep_dup
        payload['song']['kind_types']['vocal'] = value

        assert_not_empty(JSON::Validator.fully_validate(schema, payload), value.inspect)
      end
    end

    # ⚠⚠ **運用上必須の設定が、消しても `rake config:lint` を通らないこと。**
    # ⚠ **「親キーだけを required にしても、中身が欠けた設定は通り抜ける」**という
    # 逆も見る（→ docs/repo-structure.md「Ruby（RuboCop）」）。
    #
    # ⚠ `/http` は **`origin/main` からの持ち越しで schema に無かった**（#80 の緑 3）。
    # ⚠⚠ **`timeout` が欠けると 1 本の投稿が既定の 60 秒 × 再送で枠を跨ぐ**（#90 で
    # 塞いだところがそのまま戻る）。
    def test_schema_requires_the_operational_settings
      schema = YAML.load_file(File.join(Makoto.dir, 'config/schema/base.yaml'))
      valid = config.merged_raw.deep_dup

      [
        ['http'], ['http', 'retry'], ['http', 'timeout'], ['http', 'timeout', 'seconds'],
        ['logger', 'level'], ['scheduler', 'tick_stale'], ['scheduler', 'tolerance']
      ].each do |path|
        payload = valid.deep_dup
        parent = path.size > 1 ? payload.dig(*path[0..-2]) : payload
        parent.delete(path.last)

        assert_not_empty(
          JSON::Validator.fully_validate(schema, payload),
          "/#{path.join('/')} was accepted as missing",
        )
      end
    end

    # 「マスクしているつもりで素通し」を防ぐ正テスト。実際に伏せられることを見る。
    # ⚠ `errors` は `@raw`（読み込んだファイル）を検証するので、⚠⚠ **`config['/x'] = y`
    # では変わらない**（`Config < Hash` の平坦化された側だけが動く）。**差し替えて見る。**
    def with_errors(found)
      config.define_singleton_method(:errors) {found.call}
      return yield
    ensure
      config.singleton_class.remove_method(:errors)
    end

    # 🔴 **設定の検証は 1 回だけ回して覚える**（#99）。⚠⚠ **`errors` は呼ぶたびに
    # schema 全体を回す**ので、⚠ **60 秒間隔の監視から素で呼ぶと CPU を使い続ける**
    # （`Health` はリクエストごとに作られる → `MonitorApp`）。
    def test_validation_errors_are_memoised
      calls = 0
      counter = lambda do
        calls += 1
        []
      end
      with_errors(counter) do
        3.times {config.validation_errors}
      end

      assert_equal(1, calls)
    end

    # ⚠ schema の URI までログに載せない（読む側の役に立たないうえ長い）。
    def test_validation_errors_drop_the_schema_uri
      found = ['The property \'#/mastodon\' did not contain a required property in schema abc123']

      with_errors(-> {found}) do
        assert_equal(["The property '#/mastodon' did not contain a required property"],
          config.validation_errors)
      end
    end

    # 🔴 **伏せるはずのキーの値を、検査エラーの本文で出さない**（v0.6.0 のリリース前レビュー・黄）。
    # ⚠⚠ **この文字列は `/healthz` の 503 の本文と起動時の `logger.error` に載る** — ⚠ **ログの
    # マスクは `https://<鍵>@host/` の形を落とせない**（クエリでも `user:pass` でもないため）。
    def test_validation_errors_mask_secret_values
      found = ["The property '#/sentry/dsn' value \"http://#{SECRET}@o1.ingest.sentry.io/456\"" \
        " did not match the regex '^https://' in schema abc123"]

      with_errors(-> {found}) do
        assert_not_include(config.validation_errors.first, SECRET, 'DSN が素で出ている')
        assert_include(config.validation_errors.first, '#/sentry/dsn', 'どのキーが悪いかは残す')
        assert_include(config.validation_errors.first, 'did not match the regex', '理由も残す')
      end
    end

    # 🔴 **値そのものが ` did not ` を含んでも、残りを素で出さない**（Codex の P2）。
    # ⚠⚠ **最短一致だと値の途中で止まり、その先が `/healthz` の本文に出ていた。**
    def test_validation_errors_mask_values_containing_the_delimiter
      found = ["The property '#/sentry/dsn' value \"x did not #{SECRET}\"" \
        " did not match the regex '^https://' in schema abc123"]

      with_errors(-> {found}) do
        assert_not_include(config.validation_errors.first, SECRET)
      end
    end

    # ⚠ **伏せる対象でないキーは、値を出したまま**（消すと調べられない）。
    def test_validation_errors_keep_values_of_public_keys
      found = ["The property '#/mastodon/url' value \"ftp://example.com\"" \
        " did not match the regex '^https://' in schema abc123"]

      with_errors(-> {found}) do
        assert_include(config.validation_errors.first, 'ftp://example.com')
      end
    end

    # ⚠ 書き換えたら捨てる。⚠⚠ **覚えたまま古い判定を返し続けない。**
    def test_reload_forgets_the_validation
      found = ['壊れています in schema abc123']
      with_errors(-> {found}) do
        assert_not_empty(config.validation_errors)
        found = []

        assert_not_empty(config.validation_errors, '覚えている間は変わらない')
        config.reload

        assert_empty(config.validation_errors)
      end
    end

    def test_secure_dump_masks_secrets
      config['/mastodon/token'] = 'super-secret-token'
      dump = config.secure_dump

      assert_equal('(masked)', dump['/mastodon/token'])
      assert_not_include(dump.to_yaml, 'super-secret-token')
    end

    def test_secure_dump_keeps_other_values
      assert_equal(Package.version, config.secure_dump['/package/version'])
    end

    # 🔴 **落とす列がログ側とずれないこと**（#216）。⚠⚠ **`makoto config` は
    # `/logger/mask_fields` だけを見ており、上流が `ginseng-core#586` で広げた
    # 既定が届いていなかった** — ⚠ **ログでは伏せるのに CLI では平文**という形。
    #
    # ⚠ **実データでは 0 件だが、その名前のキーを設定に足した日に戻る**ので、
    # **「いま当たっていない」ではなく「同じ列を見ている」ほうを見る。**
    def test_secure_dump_masks_every_field_the_logger_masks
      fields = logger.mask_fields
      fields.each {|field| config["/masking_test/#{field}"] = 'S3CRET'}
      dump = config.secure_dump

      fields.each do |field|
        assert_equal('(masked)', dump["/masking_test/#{field}"], "#{field} が伏せられていない")
      end
      assert_not_include(dump.to_yaml, 'S3CRET')
    end

    # ⚠⚠ **上流の既定にあって `config/application.yaml` に無いキー**が対象。
    # 🔴 **設定単独を正本にしていたころ、ここが素通りしていた**（#216 の実測では
    # `apikey` / `client_secret` / `refresh_token` の 3 件）。
    def test_secure_dump_masks_the_upstream_defaults_absent_from_the_config
      configured = config['/logger/mask_fields'].map {|field| field.to_s.downcase}
      upstream_only = logger.mask_fields.reject {|field| configured.include?(field)}

      assert_not_empty(upstream_only, '上流の既定がすべて設定にも並んでいる（この正テストが空回りする）')
      upstream_only.each do |field|
        config["/masking_test/#{field}"] = 'S3CRET'

        assert_equal('(masked)', config.secure_dump["/masking_test/#{field}"])
      end
    end

    # 🔴 **`code` は上流が意図して既定から外している**（Hash のキーとしては
    # ステータスコードが普通に入る → #213）。⚠⚠ **こちらの列挙が唯一の根拠**なので、
    # **合成へ寄せたときに落としていないことを見る。**
    def test_secure_dump_keeps_masking_the_locally_configured_field
      config['/masking_test/code'] = 'S3CRET'

      assert_equal('(masked)', config.secure_dump['/masking_test/code'])
    end

    # ⚠ **上流の `mask_field?` は `key.to_s.downcase` で見る。**⚠⚠ **ここだけ
    # 完全一致にすると、ログでは伏せるのに CLI では平文**になる（v0.4.0 の
    # リリース前レビューで上流が実測した形と同じ）。
    def test_secure_dump_ignores_the_case_of_the_key
      config['/masking_test/Token'] = 'S3CRET'
      config['/masking_test/AUTHORIZATION'] = 'S3CRET'
      dump = config.secure_dump

      assert_equal('(masked)', dump['/masking_test/Token'])
      assert_equal('(masked)', dump['/masking_test/AUTHORIZATION'])
    end
  end
end
