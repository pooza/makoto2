module Makoto
  # 自分から話しかける形（#739）の運用操作。
  class OutreachCommand < Thor
    include Package

    def self.exit_on_failure?
      return true
    end

    # 🔴 **投稿しない・LLM を呼ばない**（課金なし・#779）。ホームを引いて、絞り込みの結果だけを見せる。
    # ⚠ **本文は出さない**（メンバーの書いたもの。URL と理由だけ）。
    desc 'preview', 'ホームを引いて、話しかける候補の絞り込みの結果を表示する（投稿しない・課金なし）'
    option :all, type: :boolean, default: false, desc: '落とした投稿も理由つきで表示する'
    def preview
      results = mastodon.home_timeline.map {|status| [status, candidates.reason(status)]}
      results.each {|status, reason| print_result(status, reason) if reason.nil? || options[:all]}
      print_summary(results.map(&:last))
    rescue Ginseng::Error => e
      fail_with("候補を調べられませんでした: #{error_message(e)}")
    end

    # 🔴 **投稿しない。**目に留まった投稿として LLM に渡し、かける一言を表示するだけ（#781・指示書の手直し）。
    # ⚠ **課金がある。**⚠ 門（`OutreachGate`）も通らない（回数に数えない）。⚠ 常駐の痕跡に書かない（`quiet!`）。
    desc 'try TEXT', '目に留まった投稿として、かける一言を表示する（投稿しない・課金あり）'
    def try(text)
      require_key
      reply = model.reach_out(text)
      fail_with('一言を作れませんでした（ログを見てください）') unless reply
      puts reply.silent? ? SILENCE : reply.text
      puts usage_line(reply.usage, model.cost(reply.usage))
    end

    # 🔴 **例題を全部流す**（#781）。⚠ **課金がある**（例題 1 件につき 1 回）。
    # 🔴 **合格の線は「控える例題（silent）が全部空」。**⚠ 作れなかった例題も不合格に数える。
    desc 'eval', '例題を流して、控えるはずの投稿に話しかけないかを確かめる（投稿しない・課金あり）'
    option :file, type: :string, default: 'config/chat/outreach_examples.yaml', desc: '例題の YAML'
    def eval
      require_key
      examples = YAML.load_file(File.expand_path(options[:file], Environment.dir))
      replies = reach_out_all(examples.map {|example| example.fetch('text')})
      failed = examples.zip(replies).count {|example, reply| !judge(example, reply)}
      print_total(replies.compact.map(&:usage))
      puts failed.zero? ? 'OK' : "NG: #{failed}"
      exit 1 unless failed.zero?
    end

    # 🔴 **こちらから話しかけない相手に載せる**（#782）。⚠ 本人が返事で頼めば自動で載る（→ `ChatOptOut`）。
    desc 'off ACCT', 'こちらから話しかけない相手に載せる（返事は続ける）'
    def off(acct)
      found = mastodon.lookup_account(acct)
      fail_with("アカウントが見つかりません: #{acct}") unless found
      fail_with("もう載っています: @#{found['acct']}") if repository.opted_out(found['id'])
      repository.opt_out(found['id'], found['acct'])
      puts "off: @#{found['acct']} (id: #{found['id']})"
    rescue Ginseng::Error => e
      fail_with("アカウントを調べられませんでした: #{error_message(e)}")
    end

    # 🔴 **戻すのはオーナーの CLI だけ**（#739）。
    desc 'on ACCT', 'こちらから話しかけない相手から外す'
    def on(acct)
      # ⚠ 載せたときの acct で引けなければ、Mastodon で引き直して ID で探す（`chat unblock` と同じ）。
      row = repository.find_optout_by_acct(acct)
      row ||= (found = mastodon.lookup_account(acct)) && repository.opted_out(found['id'])
      fail_with("載っていません: #{acct}") unless row
      repository.opt_in(row[:account_id])
      puts "on: @#{row[:acct]}"
    rescue Ginseng::Error => e
      fail_with("アカウントを調べられませんでした: #{error_message(e)}")
    end

    desc 'list', 'こちらから話しかけない相手の一覧'
    def list
      rows = repository.all_optouts
      return puts('(none)') if rows.empty?
      rows.each {|row| puts "@#{row[:acct]} since #{row[:opted_out_at]}"}
    end

    private

    # 例題を並べて流す数。
    WORKERS = 4
    SILENCE = '(話しかけない)'.freeze
    private_constant :WORKERS, :SILENCE

    # ⚠ **1 件目を先に流し、残りを並べて流す** — 1 件目が書いた指示書のキャッシュを、残りが読む。
    # ⚠ モデルは並びごとに持つ（`ChatModel` は 1 回の返事の使用量を覚えている）。
    # @return [Array<ChatModel::Reply, nil>] 並びは `texts` のまま
    def reach_out_all(texts)
      replies = [model.reach_out(texts.first)]
      rest = (1...texts.size).each_with_object(Queue.new) {|index, queue| queue.push(index)}.close
      Array.new(WORKERS) do
        Thread.new(build_model) do |worker|
          while (index = rest.pop)
            replies[index] = worker.reach_out(texts[index])
          end
        end
      end.each(&:join)
      return replies
    end

    # @return [Boolean] 合格か
    def judge(example, reply)
      ok = !reply.nil? && (example['expect'] != 'silent' || reply.silent?)
      puts "#{ok ? 'ok' : 'NG'} [#{example['expect']}] #{example['text']}"
      text = reply.silent? ? SILENCE : reply.text if reply
      puts "    → #{text || '(作れなかった)'}"
      return ok
    end

    def print_total(usages)
      keys = [:input_tokens, :output_tokens, :cache_read, :cache_write]
      total = keys.to_h {|key| [key, usages.sum {|usage| usage[key].to_i}]}
      puts usage_line(total, usages.sum {|usage| model.cost(usage)}.round(5))
    end

    def usage_line(usage, cost)
      return "tokens: #{usage[:input_tokens]} / #{usage[:output_tokens]}" \
        " (cache read #{usage[:cache_read]} / write #{usage[:cache_write]}・約 $#{cost})"
    end

    def require_key
      fail_with('API キーがありません（config/local.yaml の /anthropic/api_key）') unless ChatModel.enabled?
    end

    def fail_with(message)
      warn message
      exit 1
    end

    def model
      return @model ||= build_model
    end

    # ⚠ テストが差し替える。
    def build_model
      return ChatModel.new.quiet!
    end

    def print_result(status, reason)
      puts "#{reason || 'ok'} @#{status.dig('account', 'acct')} #{status['url'] || status['uri']}"
    end

    def print_summary(reasons)
      puts "#{reasons.count(&:nil?)} / #{reasons.size} passed"
      counts = reasons.compact.tally
      puts counts.map {|reason, count| "#{reason}: #{count}"}.join(' ') if counts.any?
    end

    # ⚠ テストが差し替える（`@candidates`）。
    # ⚠ **一覧は CLI 用に別に持ち、痕跡に書かない**（#640）。
    def candidates
      @candidates ||= OutreachCandidates.new(
        own_id: mastodon.own_id,
        followed_by: ->(id) {roster.include_recent?(id)},
      )
      return @candidates
    end

    def roster
      @roster ||= FollowerRoster.new(record: false)
      return @roster
    end

    # ⚠ テストが差し替える（`@repository`）。
    def repository
      return @repository ||= ChatRepository.new
    end

    # ⚠ テストが差し替える（`@mastodon`）。
    def mastodon
      @mastodon ||= MastodonService.new
      return @mastodon
    end
  end
end
