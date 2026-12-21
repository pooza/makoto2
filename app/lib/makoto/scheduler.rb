module Makoto
  # 常駐プロセスに内蔵するスケジューラ。ハートビートと、枠に載せた投稿
  # （`PostingJob`）を回す。
  #
  # ⚠⚠ **枠ごとにジョブを登録しない。**ライブは 8 時間で 240 枠あり、枠の数だけ
  # 登録すると日をまたぐたびに登録し直すことになる（＝進行位置を状態として持つのと
  # 同じ）。**一定間隔で叩き（tick）、そのつど「いま枠の頭か」を時刻から計算する。**
  # ⚠ 落ちて戻ってきても位置がずれない（→ #10）。
  #
  # ⚠ **投稿の中身はここに書かない。**何を投稿するかはライブ（#13）・朝挨拶（#17）・
  # 曲紹介（#16）がそれぞれ `PostingJob` を作って `register` する。
  class Scheduler
    include Singleton
    include Package

    attr_reader :scheduler

    def exec
      schedule_heartbeat
      schedule_posts
      @scheduler.join
    end

    def shutdown
      @scheduler.shutdown(:kill)
    end

    # 🔴 **窓の検査はクラスに置く**（#276）。⚠⚠ **`rake config:lint` が `Scheduler.instance`
    # を作らずに当てるため** — ⚠ **インスタンスは作った時点で rufus のスレッドを起こす。**
    #
    # 🔴 **落とすのは強い窓だけ**（#255）。⚠ 弱い窓は `weak_conflicts` が拾って警告に回す。
    def self.validate_window(job)
      CommentaryWindow.strong.each do |window|
        next unless window.conflict?(job.timetable)
        raise Ginseng::ConfigError,
          "scheduler: #{job.name} (#{job.timetable}) must avoid the commentary window (#{window})"
      end
    end

    # ⚠ **弱い窓と重なる窓**（#255）。⚠⚠ **投稿は止めない** — 起動ログと下見で警告するだけ
    # （「同時でも矛盾はしないが慌ただしい」・2026-09-05 / 09-29・オーナー）。
    # 🔴 **ライブの枠は見ない**（`/commentary/weak_exempt`・2026-11-06・オーナー判断）。
    def self.weak_conflicts(job)
      return [] if CommentaryWindow.weak_exempt?(job.name)
      return CommentaryWindow.weak.select {|window| window.conflict?(job.timetable)}
    end

    # 投稿を登録する。⚠ `exec` の前に呼ぶこと。
    #
    # 🔴 **ここが「自分から出す投稿」の唯一の入口**（#172・Codex の P2）。⚠⚠ **強い実況の
    # 窓（日曜 08:30〜09:00）に落ちる枠は、ここで落とす**（弱い窓は警告だけ・#255） — ⚠ **機能ごとに検査すると、
    # 次に足す枠が同じ検査を持つ保証が無い**（→ `CommentaryWindow`）。
    #
    # ⚠ **応答の経路には掛からない**（#18 / #29）。**窓が止めるのは自分から出すほうだけ**
    # で、⚠⚠ **呼ばれて答えるのは割り込みではなく参加**（→ docs/design.md）。
    def register(job)
      self.class.validate_window(job)
      warn_weak_windows(job)
      @jobs.push(job)
      logger.info(scheduler: 'register', post: job.name, timetable: job.timetable.to_s)
      return self
    end

    # ⚠ **弱い窓の警告**（#255）。🔴 **重なりと、壊れた弱い窓の両方を言う**（どちらも投稿は止めない）。
    def warn_weak_windows(job)
      self.class.weak_conflicts(job).each do |window|
        logger.warn(
          scheduler: 'register', post: job.name, timetable: job.timetable.to_s,
          message: 'overlaps a weak commentary window', window: window.to_s
        )
      end
      CommentaryWindow.broken_weak.each do |window|
        logger.warn(
          scheduler: 'register', post: job.name, message: 'weak commentary window is broken',
          window: window.name, error: window.error.message
        )
      end
      return nil
    end

    # 🔴 **起動時の検査で登録を見送った投稿**（#350 → `MakotoDaemon#register_jobs`）。
    # ⚠ **痕跡に残して `/healthz` に言わせる**（→ `Health#errors`）。
    #
    # @param name [String] 投稿の名前（ライブは 4 本まとめて `live`）
    # @param reason [String] 人が読む理由
    def reject(name, reason)
      @rejected[name.to_s] = reason
      logger.error(scheduler: 'reject', post: name.to_s, reason: reason)
      return self
    end

    # 見送った投稿と理由。⚠ **無ければ空。**
    def rejected
      return @rejected.dup
    end

    # 🔴 **見張る別スレッド**（#611）。`-> {name => Thread or nil}`。⚠ nil は起こしていない（切ってある）。
    # ⚠ 常駐が渡す（→ `MakotoDaemon#start`）。
    attr_writer :thread_watch

    # 死んでいる別スレッドの名前。⚠ 見張りが無ければ nil（痕跡を書き直さない）。
    def dead_threads
      return nil unless @thread_watch
      return @thread_watch.call.filter_map {|name, thread| name.to_s if thread && !thread.alive?}
    end

    def clear
      @jobs.clear
      @rejected.clear
      @thread_watch = nil
      return self
    end

    # 1 回ぶんの叩き。⚠⚠ **1 本の投稿が落ちても他を巻き込まない。**ライブ当日に
    # 1 本の例外で残りの枠を全部落とすのが最悪の壊れ方（→ docs/health.md
    # 「投稿の欠落は詰めない」）。
    def tick(time = nil)
      time ||= Time.now
      results = @jobs.map do |job|
        job.exec(time)
      rescue => e
        logger.error(scheduler: 'tick', post: job.name, error: e)
        report_error(e, post: job.name)
        next nil
      end
      record_tick
      return results
    end

    private

    # ⚠⚠ **tick が回ったこと自体を痕跡に残す**（#80 の黄 7）。⚠ **ハートビートは別の
    # rufus ジョブ**なので、**tick 側だけが詰まっても `at` は更新され続ける** —
    # 「生きているが投稿していない」の検知が、まさにその状態で効かなかった。
    #
    # ⚠ **投稿が 1 本も出なくても記録する。**ここで見たいのは**枠を見に行けているか**
    # であって、投稿の成否は別の痕跡が持つ（→ `Heartbeat` 冒頭の表）。
    # ⚠⚠ **書けなくても tick は止めない**（痕跡は観測のためのもの）。
    def record_tick
      dead = dead_threads
      report_dead_threads(dead)
      Heartbeat.record_tick(dead_threads: dead)
    rescue => e
      logger.error(scheduler: 'tick', error: e)
      report_error(e)
    end

    # 🔴 **新しく死んだスレッドを見つけた 1 回だけ Sentry へ**（#639・Kuma の口より小さく済むほうを選んだ）。
    # ⚠⚠ `makoto status` にしか出ないと、返事が止まっても次の同期まで気づかない。⚠ 続いていることは status が言う。
    #
    # 🔴 **殺した例外（原因）を送る**（#646）。⚠⚠ stderr は `/dev/null` なので、名前だけでは何で死んだかが残らない。
    # ⚠ 例外で死んでいなければ（`kill` や本体が終わった）、従来どおり名前だけの `RuntimeError`。
    def report_dead_threads(dead)
      return unless dead
      threads = @thread_watch&.call || {}
      (dead - Heartbeat.dead_threads).each do |name|
        cause = thread_cause(threads[name] || threads[name.to_sym])
        entry = {scheduler: 'thread_watch', thread: name, message: 'dead', error: cause}
        logger.error(entry.compact)
        error = cause || RuntimeError.new("thread #{name} is dead")
        report_error(error, scheduler: 'thread_watch', thread: name)
      end
    rescue => e
      logger.error(scheduler: 'thread_watch', error: e)
    end

    # 死んだスレッドを殺した例外。⚠ 例外で死んでいなければ nil。
    #
    # ⚠⚠ **`join` は、スレッドを殺した例外を呼んだ側で上げ直す。**`StandardError` 以外（`NoMemoryError` など）で
    # 死んでいても、ここで受けないと tick のスレッドまで道連れにするので、`Exception` まで受ける。
    def thread_cause(thread)
      return nil unless thread
      thread.join(0)
      return nil
    rescue Exception => e # rubocop:disable Lint/RescueException
      return e
    end

    def initialize
      @scheduler = Rufus::Scheduler.new
      @jobs = []
      @rejected = {}
    end

    def schedule_heartbeat
      interval = config['/scheduler/heartbeat/interval']
      @scheduler.every interval, first: :now do
        # 🔴 **`version` / `jobs` は版を粗くしか区別しない**（#242）— ⚠⚠ **同じ `0.6.0` / `7` の
        # まま何コミットでも進む**ので、**起動時に読み込んだ `revision` を並べる。**
        logger.info(
          scheduler: 'heartbeat', version: Package.version, revision: Package.revision, jobs: jobs,
        )
        # 🔴 **日付を騙している間は鳴らし続ける**（#110）。⚠⚠ **リハーサルの
        # つもりで無い常駐が偽の日付で動いていたら、それは事故。**⚠ **1 回きりの
        # 起動ログでは、後から入った人が気づけない。**
        logger.warn(time_travel: TimeTravel.describe) if TimeTravel.active?
        # ⚠ **監視はログではなくこの痕跡を見る**（→ `Heartbeat` / `Health`）。
        # 書けなくてもハートビートそのものは止めない（下の rescue の内側）。
        Heartbeat.touch(jobs: jobs, job_names: job_names, rejected: rejected)
      rescue => e
        logger.error(scheduler: 'heartbeat', error: e)
        report_error(e)
      end
    end

    # ⚠ 登録が 1 つも無ければ tick そのものを作らない。空回りのログを増やさない。
    def schedule_posts
      return nil if @jobs.empty?
      # ⚠⚠ **登録を先に済ませる。**下の初回の tick は投稿を伴うので、HTTP の再送で
      # 秒単位に伸びうる。⚠ **後に登録すると、伸びている間に次の枠が tolerance ごと
      # 過ぎて落ちる**（ライブの枠は 2 分間隔）。
      @scheduler.every config['/scheduler/tick'] do
        tick
      end
      # ⚠⚠ **最初の 1 回はここで叩く。**`every` は最初の間隔を待つので、これが無いと
      # 枠の頭 ＋ tolerance の内側で再起動したときに**その枠が落ちる**（→ #47）。
      # ⚠ 位置の計算そのものは正しいのに、**再起動直後にそれを呼ぶ機会が無い**という
      # 形で「落ちて戻ってきても位置がずれない」が効かなくなっていた。
      # 🔴 **初回が伸びて `every` の 1 回目と重なっても、同じ枠は 1 回しか処理されない**
      # （→ `PostingJob#claim`）。⚠⚠ **以前はここを冪等キーに任せていたが、実機の
      # Mastodon は 2 通目を畳まず 500 を返した**（#109・2026-08-18 実測）。
      # ⚠ **畳んでくれることを当てにしない。**
      tick
      return @jobs.size
    end

    # 登録された投稿の数。0 のままなら「常駐しているが何もしていない」状態が
    # 検知できる。⚠ ハートビート自身や tick は数えない。
    def jobs
      return @jobs.size
    end

    # ⚠ **本数だけでは「morning が居る」を確かめられない**（#242・PR #238 の Codex の P2）。
    def job_names
      return @jobs.map(&:name)
    end
  end
end
