module Makoto
  # 常駐の健全性。**監視（monit / Uptime Kuma）が叩く口**であり、`makoto status` の
  # 中身でもある。
  #
  # ⚠⚠ **「プロセスが生きているか」だけでは足りない。**systemd の `Restart=always` は
  # プロセスの死しか見ないので、**常駐したまま何もしていない**状態を拾えない。
  # ⚠ 実際に 2026-08-05〜08 の 3 日間、`jobs: 0`（投稿の登録が 0 本）のまま生きていた
  # （→ #15）。**「生きている」と「仕事をしている」を分けて見る。**
  #
  # ## 終了コード
  #
  # | 値 | 意味 | 監視の扱い |
  # | --- | --- | --- |
  # | 0 | 健全 | 何もしない |
  # | 1 | ⚠ **異常** — 死んでいる／投稿を 1 本も持たない／ハートビートが止まった | **復旧させる** |
  # | 2 | ⚠ **警告** — 孤児プロセスがある／**投稿が続けて落ちている** | **人が見る。復旧は叩かせない** |
  #
  # ⚠⚠ **孤児で復旧を叩かせないのは、再起動の瞬間に一時的に 2 本になりうるから。**
  # ここで再起動を叩くと、検知 → 再起動 → 検知のループになる。⚠ **孤児は「溜まる」
  # のが問題**（旧実装は 11 日分溜めた）なので、即時の自動復旧より人の目が要る。
  #
  # ## ⚠ 投稿の失敗を「異常」ではなく「警告」に置く理由（#78）
  #
  # ⚠⚠ **再起動で直らないから。**投稿が落ちる原因は**トークンの失効・設定の欠落
  # （#77）・`source` の不具合・Mastodon 側の障害**で、**どれも常駐を入れ直しても
  # 変わらない。**⚠ ここを 1（復旧させる）にすると、**検知 → 再起動 → また失敗**を
  # 延々と繰り返し、⚠⚠ **ライブ当日には再起動のたびに初回 tick が走る**
  # （→ `Scheduler#schedule_posts`）。**孤児で復旧を叩かせないのと同じ形。**
  #
  # ⚠ **#78 の起票は `errors` に置く案だったが、上の理由で `warnings` にした。**
  # **検知できること自体が目的**で、**8 時間 1 回きりのライブでは、機械の再起動より
  # 人が見るほうが要る。**
  #
  # ## ⚠⚠ この警告は自然には消えない
  #
  # ⚠ **消えるのは「次に 1 本投稿できたとき」だけ。**時間で薄れない。
  # **MAKOTO は平常日でも数本しか投稿しない**ので、⚠⚠ **時間で消える形にすると
  # 「投稿していない期間」＝ 検証されていない期間に、警告のほうが先に消える。**
  # ⚠ **直したあと、次の枠が来るまで黄色が残るのは意図した挙動。**
  class Health
    include Package
    include HealthOutreach
    include HealthDatabase
    # ⚠ 孤児の判定に使う argv の規則。⚠⚠ **常駐自身の `alive?` も同じものを見る**
    # （→ `ProcessIdentity`・#80 の黄 6）。
    include ProcessIdentity

    OK = 0
    ERROR = 1
    WARNING = 2

    # LLM の API が何回続けて落ちたら言うか（#611）。⚠ 1〜2 回は一時的な不調でありうる。
    CHAT_FAILURE_LIMIT = 3
    # 記憶（自分の最近の投稿）が何回続けて引けなかったら言うか（#701）。⚠ 1 回の取りこぼしで数時間残さない。
    # ⚠ いまは `CHAT_FAILURE_LIMIT` と同じ数だが、数えているものが違うので分けておく（#742）。
    CHAT_MEMORY_FAILURE_LIMIT = 3

    attr_reader :daemon

    # @param proc_dir [String] プロセスの一覧を読む場所。⚠ **テストが差し替える**
    def initialize(daemon: nil, now: nil, proc_dir: ProcessIdentity::PROC_DIR)
      @daemon = daemon || MakotoDaemon.new(proc_dir: proc_dir)
      @now = now
      @proc_dir = proc_dir
    end

    def now
      return @now || Time.now
    end

    def pid
      return @daemon.pid
    end

    def alive?
      return @daemon.alive?
    end

    def jobs
      return Heartbeat.jobs
    end

    # 🔴 **痕跡を書いたのが pid ファイルの常駐か**（#242・Codex の P2）。
    #
    # ⚠⚠ **痕跡のファイルは 1 つを共有する**ので、**再起動の直後**（`record_start` は前の
    # ハートビートを残し、`touch` は `Scheduler#exec` まで走らない）や**孤児がまだ書いている
    # とき**に、⚠ **新しい PID と古い／別のプロセスの `revision` を組み合わせて見せてしまう。**
    # 🔴 **「動いているもの」を言う行が、まさに取り違えを隠す形になる**ので、合わなければ出さない。
    def own_heartbeat?
      recorded = Heartbeat.read&.dig(:pid)
      return false unless recorded && pid
      return recorded.to_i == pid.to_i
    end

    # 痕跡の持ち主と、そこから読む身元（#354）。⚠ `own` が偽なら `job_names` / `revision` / `sentry` / `outreach` は nil。
    Identity = Data.define(:owner, :own, :jobs, :job_names, :revision, :sentry, :outreach)

    # 🔴 **痕跡を 1 回だけ読み、持ち主・本数・名前・リビジョンを同じ版から出す**（#354・Codex の P2）。
    # ⚠⚠ **痕跡は別のプロセスも書く**ので、**持ち主と名前を別々に読むと、間で持ち主が替わって
    # 「古い本数を、持ち主の注記なしで」出しうる。**⚠ **`makoto status` はこれを使う。**
    def identity
      record = Heartbeat.read || {}
      owner = record[:pid]&.to_i
      own = !owner.nil? && !pid.nil? && owner == pid.to_i
      return Identity.new(
        owner: owner,
        own: own,
        jobs: record[:jobs],
        **[:job_names, :revision, :sentry, :outreach].to_h {|key| [key, own ? record[key] : nil]},
      )
    end

    def heartbeat_age
      return Heartbeat.age(now)
    end

    # 最後の成功からの、連続した失敗の数。⚠ **本文の無い枠は数に入っていない。**
    def posting_failures
      return Heartbeat.failures
    end

    # 最後に投稿できた時刻。⚠ **一度も無ければ nil**（起動直後・原稿がまだ無い時期）。
    def posted_at
      return Heartbeat.posted_at
    end

    # pid ファイルに無い常駐プロセス。⚠ **旧実装が孤児プロセスを 11 日分撒いた件の
    # 再発検知**（→ docs/health.md「プロセスの寿命を設計に含める」）。
    #
    # ⚠⚠ **`/proc` が読めない環境では nil を返す。**「孤児は無い」と嘘をつくと、
    # 監視しているつもりで無防備になる。
    def orphans
      return scan_orphans.first
    end

    # 最後に tick が回った時刻。⚠ **一度も無ければ nil。**
    def ticked_at
      return Heartbeat.ticked_at
    end

    # 最後に常駐が起き上がった時刻。⚠ **一度も無ければ nil。**
    #
    # ⚠⚠ **`ticked_at` と対で読むもの**（→ `Heartbeat.tick_stale?`）。⚠ **初回の tick は
    # 枠を回し終えるまで痕跡を書かない**ので、**起動直後の猶予はこちらが基準になる。**
    # ⚠ **`makoto status` の tick の行が「いつからの猶予か」を言えるように出す**（#150）。
    def started_at
      return Heartbeat.started_at
    end

    # 🔴 **常駐が日付を騙しているか**（#174 → `Heartbeat.touch`）。⚠ **騙していなければ nil。**
    #
    # ⚠⚠ **`identity` の `revision` と違って身元（`own`）で落とさない。**⚠ **あちらは
    # 「動いているもの」を言う行なので取り違えを隠すほうが危ない**が、🔴 **こちらは
    # 危険の合図** — **取り違えのおそれより、黙るおそれを重く見る。**⚠⚠ **痕跡に
    # 残っていれば言う**（誰が書いたかは `systemctl show makoto2 -p Environment` で確かめる）。
    def travel
      return Heartbeat.travel
    end

    # 復旧させるべき問題。⚠ **空なら健全。**
    #
    # ⚠⚠ **tick を別に見る**（#80 の黄 7）。⚠ **ハートビートは tick とは別の rufus
    # ジョブ**なので、**tick 側だけが詰まってもハートビートは動き続ける** —
    # 🔴 **「生きているが仕事をしていない」を見るための痕跡が、まさにその状態で
    # 健全を返していた。**⚠ **これは再起動で直りうるので `errors`**（投稿の失敗が
    # 警告どまりなのとは逆）。
    def errors
      results = []
      return results.push("#{@daemon.app_name} is not running") unless alive?
      results.push('heartbeat is stale') if Heartbeat.stale?(now)
      results.push('scheduler tick is stale') if Heartbeat.tick_stale?(now)
      results.push('no posting job is registered') if jobs.to_i.zero?
      results.push(*rejected_errors)
      results.push(*config_warnings)
      return results
    end

    # 🔴 **起動時の検査で登録を見送った投稿**（#350 → `MakotoDaemon#register_jobs`）。
    #
    # ⚠⚠ **常駐は起動を拒まない**ので、**ここが言わないと「`jobs` が 1 本少ないまま
    # 健全」になる**（#15 の `jobs: 0` と同じ構図）。⚠ **設定エラーと同じく再起動では
    # 直らないが、同じ理由で `errors` に置く**（→ `config_warnings`）。
    #
    # ⚠ **いま生きている常駐が書いたものだけ**（→ `own_heartbeat?`）。
    def rejected_errors
      return [] unless own_heartbeat?
      return Heartbeat.rejected.map {|name, reason| "#{name} is not registered: #{reason}"}
    end

    # 設定が JSON Schema を通らないこと（#99）。⚠ **通れば空。**
    #
    # ⚠⚠ **`rake config:lint` は開発機で流すもの**で、⚠ **稼働ホストにしか無い
    # `config/local.yaml` は検証を一度も通っていなかった**（`monitor.bind` のように
    # **レシピが作らず `local.yaml` にしか無い値**がある → chubo2 の infra-note）。
    #
    # 🔴 **効くのは「起動はしたが、その設定を使う瞬間に落ちる」形。**⚠⚠ **枠の中で
    # 読む値が欠けていると `PostingJob` の rescue に飲まれ、「登録ジョブ 5 で健全」の
    # まま 160 枠が沈黙する**（#77 と同じ構図）。
    #
    # ## ⚠⚠ これは `warnings` ではなく `errors` に置いた（2026-08-21・オーナー判断）
    #
    # ⚠ **#78（投稿の失敗）を `warnings` にしたのは「再起動で直らないから」**で、
    # ⚠⚠ **設定エラーも再起動では直らない。**🔴 **それでも `errors` に置くのは、
    # 「気付けること」を優先したため。**
    #
    # ⚠⚠ **いま自動で復旧を叩くものは無い**（Kuma は通知のみ・monit は廃止 →
    # chubo2 の infra-note）ので、**検知 → 再起動のループにはならない。**
    # 🔴 **自動復旧を足すときは、この 1 行を `warnings` 側へ移すこと。**
    def config_warnings
      found = config.validation_errors
      return [] if found.empty?
      return ["config is invalid (#{found.size}): #{found.first}"]
    end

    # 人が見るべき問題。⚠ **復旧は叩かせない。**
    def warnings
      results = []
      # ⚠ 死んでいるときは `errors` の側が言うので、ここでは重ねない。
      results.push(*posting_warnings) if alive?
      results.push(*sentry_warnings) if alive?
      results.push(*stream_warnings) if alive?
      results.push(*database_warnings, *chat_warnings) if alive?
      results.push(*thread_warnings) if alive?
      results.push(*follow_warnings) if alive?
      results.push(*skipped_warnings) if alive?
      results.push(*orphan_warnings)
      return results
    end

    # 🔴 **メンションの受信が止まっていること**（#29）。
    #
    # ⚠⚠ **`errors`（＝ 復旧させる）には置かない** — 🔴 **受信の不調の多くは相手（Mastodon の
    # Streaming）側**で、⚠ **常駐は自分で繋ぎ直し続けている**（→ `MentionListener`）。
    # ⚠⚠ **再起動で投稿の側まで巻き込まない。**
    #
    # ⚠ **受信を切っている（`/streaming/enabled: false`）なら言わない。**⚠ **いま生きている常駐が
    # 書いた痕跡だけ**（→ `own_heartbeat?`）— 🔴 **起き直した直後に前の常駐の古い時刻で鳴らない。**
    def stream_warnings
      return [] unless MentionListener.enabled? && own_heartbeat?
      return [] unless Heartbeat.stream_stale?(now)
      return ["mention stream is stale (limit #{Heartbeat.stream_limit.round}s)"]
    end

    # 🔴 **チャットボットが返事を作れない状態**（#18）。⚠⚠ **チャットボットは失敗したら黙る**ので、
    # ここが言わないと、キーの期限切れが外から何も起きていないように見える（2026-11-08・オーナー）。
    #
    # ⚠ **`errors` には置かない** — 再起動してもキーは直らない（→ `sentry_warnings` と同じ理由）。
    # ⚠ **起動の前に書かれたものも言う** — 再起動してもキーは直らない。⚠ 消えるのは次に 1 回通ったとき。
    def chat_warnings
      return [] unless ChatResponder.configured?
      return ['chat is enabled but there is no API key'] unless ChatModel.enabled?
      return chat_trace_warnings + outreach_warnings
    end

    # 🔴 **黙り続けている状態**（#611）。⚠ **いま生きている常駐が書いたものだけ**ではない — キーの失効・API の
    # 失敗・一覧の未取得は再起動では直らないので、前の常駐の痕跡も言う（消えるのは次に通ったとき）。
    # ⚠ 死んだスレッドだけは、いまの常駐の tick が書いたものに限る（→ `thread_warnings`）。
    def chat_trace_warnings
      results = []
      failed_at = Heartbeat.chat_auth_failed_at
      results.push("chat API key was rejected at #{failed_at.getlocal.iso8601}") if failed_at
      failures = Heartbeat.chat_failures
      if failures >= CHAT_FAILURE_LIMIT
        since = Heartbeat.chat_failed_since&.getlocal&.iso8601
        results.push("chat API failed #{failures} times in a row (since #{since})")
      end
      unloaded = Heartbeat.followers_unloaded_since
      results.push("followers have not been loaded since #{unloaded.getlocal.iso8601}") if unloaded
      # 🔴 **記憶（自分の投稿）が引けない**（#680 の B4）。⚠ その間は「いま」だけで答えている。
      # ⚠ 記憶を切っている間は出さない（引き直さないので痕跡が消えず、出たまま残っていた・v1.2.0 のリリース前レビューの黄）。
      # ⚠ 続けて `CHAT_MEMORY_FAILURE_LIMIT` 回引けなかったときだけ（1 回の取りこぼしで数時間残さない・#701）。
      forgotten = Heartbeat.chat_memory_unavailable_since if config.on?('/chat/memory/enabled')
      if forgotten && Heartbeat.chat_memory_failures >= CHAT_MEMORY_FAILURE_LIMIT
        results.push("chat memory has been unavailable since #{forgotten.getlocal.iso8601}")
      end
      # 🔴 **取りこぼしに追いつけていない**（#610・v1.0.1 のリリース前レビュー）。⚠ その間は起点が止まっている。
      pending = Heartbeat.catch_up_pending_since
      results.push("mention catch-up has been failing since #{pending.getlocal.iso8601}") if pending
      return results
    end

    # 🔴 **外すフォローが歯止めを超えて止まっている**（#614）。⚠ 再起動では直らないので、前の常駐の痕跡も言う。
    def follow_warnings
      found = Heartbeat.follow_over_limit
      # ⚠ 突き合わせを切ってあれば言わない（消す `sync` が走らない・v1.0.1 のリリース前レビュー）。
      return [] unless found && FollowSync.enabled?
      since = found[:since]&.getlocal&.iso8601
      held = "follow sync is holding #{found[:count]} unfollows (over the limit #{found[:limit]})"
      return ["#{held} since #{since} — check with `makoto chat follow-sync`"]
    end

    # 🔴 **枠が見送った**（誕生日のお祝い・v1.4.0 のリリース前レビューの黄 1）。⚠ 再起動では直らないので、前の常駐の痕跡も言う。
    # ⚠ 言い続けるのは 24 時間（誕生日は 1 日 1 回なので、次の日の同じ時刻まで）。
    def skipped_warnings
      return Heartbeat.skipped_posts(within: 24 * 60 * 60, now:).map do |name, found|
        "#{name} skipped at #{found[:at].getlocal.iso8601}: #{found[:reason]}"
      end
    end

    # 🔴 **別スレッドが死んでいる**（#611）。⚠ 受信・返事・フォローの突き合わせは、死んでも常駐は落ちない。
    def thread_warnings
      return [] unless own_heartbeat?
      return Heartbeat.dead_threads.map {|name| "thread #{name} is dead"}
    end

    # 最後にメンションの受信で何かが届いた時刻（#29）。⚠ **一度も無ければ nil。**
    def streamed_at
      return Heartbeat.streamed_at
    end

    # 🔴 **常駐の Sentry が DSN を持つのに送れないこと**（#347・Codex の P2）。⚠ **画面に赤で出すだけ
    # では、終了コードが 0 のまま**で自動の目が拾わない。
    #
    # ⚠⚠ **`errors`（＝ `/healthz` の 503・復旧させる）には置かない** — 🔴 **再起動しても DSN は
    # 直らない**ので、**検知 → 再起動 → また検知**を繰り返すだけ（→ 投稿の警告を `warnings` に
    # 置いた理由と同じ）。⚠ **見るのは常駐が痕跡に書いた状態だけ**（→ `identity`）。
    def sentry_warnings
      return [] unless identity.sentry == 'misconfigured'
      return ['sentry is misconfigured (a DSN is set but nothing will be sent)']
    end

    # 投稿が続けて落ちていること（#78）。⚠ **`warnings` から分けて取れるようにして
    # あるのは、HTTP の口を分けるため**（→ `MonitorApp`）。
    #
    # ⚠⚠ **この警告は sticky で、消えるのは「次に 1 本投稿できたとき」だけ。**孤児と
    # 同じ口に載せると、⚠ **赤のまま残っている間に本物の孤児が埋もれる。**
    def posting_warnings
      return [] unless Heartbeat.failing?
      return [posting_failure_message]
    end

    # 孤児プロセスがあること。⚠ **`/proc` が読めないときも黙らない**（→ `orphans`）。
    #
    # 🔴 **孤児が見つかっても、読めなかった項目があればそれも言う**（#166）。⚠⚠ **以前は
    # 見つかった時点で「読めなかった」を捨てていた**ので、**「孤児 3 件」と出ているときに
    # 「実はもっとあるかもしれない」が消えていた。**⚠ **`orphans` の戻り値の型は増やさない**
    # （`nil` / 配列のまま）ので、**1 回の走査から両方を取る**（→ `scan_orphans`）。
    def orphan_warnings
      found, unreadable = scan_orphans
      return ['cannot read /proc (orphan check skipped)'] if found.nil?
      return [] if found.empty?
      warnings = ["orphan process: #{found.join(', ')}"]
      warnings.push('cannot read /proc (some entries skipped)') if unreadable
      return warnings
    end

    def code
      return ERROR if errors.any?
      return WARNING if warnings.any?
      return OK
    end

    private

    # ⚠ **「何本続けて落ちたか」と「最後に出たのはいつか」を両方出す。**
    # ⚠⚠ **人が見る前提の警告**なので、次に何を確かめればよいかがここで分かること。
    # 🔴 **どの枠が落ちているかを出す**（#86）。⚠⚠ **枠ごとに数えるようにした以上、
    # 「何回落ちたか」だけでは復旧の手掛かりにならない** — ⚠ **`morning` が落ちて
    # いるのと `announcement` が落ちているのでは、見に行く先が違う。**
    #
    # ⚠ **`last success` は全枠のもの**（**枠ごとの時刻は痕跡の `posts` にある**）。
    def posting_failure_message
      last = posted_at ? posted_at.getutc.iso8601 : 'never'
      posts = Heartbeat.failing_posts.map {|name, count| "#{name} x#{count}"}.join(', ')
      if posts.empty?
        return "posting failed #{posting_failures} times in a row (last success: #{last})"
      end
      return "posting failed: #{posts} (limit #{Heartbeat.failure_limit}, last success: #{last})"
    end

    # `[孤児（読めなければ nil）, 読めなかった項目があったか]`。
    #
    # ⚠⚠ **`/proc` が読めない環境では nil。**「孤児は無い」と嘘をつくと、監視しているつもりで
    # 無防備になる。⚠ **読めた孤児は捨てない**（他の項目が読めなくても）。
    def scan_orphans
      return [nil, true] unless File.directory?(@proc_dir)
      unreadable = false
      found = Dir.glob(File.join(@proc_dir, '[0-9]*')).filter_map do |dir|
        orphan_pid(dir)
      rescue Errno::EACCES
        unreadable = true if File.owned?(dir)
        next nil
      rescue SystemCallError
        unreadable = true
        next nil
      end
      return [found.sort, unreadable] if found.any?
      return [nil, true] if unreadable
      return [[], false]
    rescue SystemCallError
      return [nil, true]
    end

    def orphan_pid(dir)
      found = File.basename(dir).to_i
      return nil if found.zero?
      return nil if found == pid
      return nil if found == Process.pid
      return nil unless daemon?(argv(dir))
      return found
    end
  end
end
