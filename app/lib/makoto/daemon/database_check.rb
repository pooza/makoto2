module Makoto
  # 起き上がったときに DB に繋ぎ、版を確かめる（#839）。`MakotoDaemon` に混ぜる。
  module DatabaseCheck
    private

    # ⚠ **投稿の経路が使うのと同じ接続を掴む**（#80 の緑 5）。
    #
    # 🔴 **以前はここで別に `Sequel.connect` して PRAGMA を当てていたが、その接続は
    # 誰も使っていなかった** — ⚠⚠ **原稿を引く口が使うのは `Database.connection` の
    # ほう**なので、**WAL も busy_timeout も効いていなかった。**⚠ **PRAGMA は
    # `Database.connect` に移した**ので、**この先増やすぶんも空振りしない。**
    def connect_db
      return Database.connection
    end

    # 🔴 **マイグレーションを当て忘れて起き上がったことを見る**（#839）。⚠⚠ 見ないと、返事のたびに LLM を呼んだ後で
    # 記録に落ち、返事が出ないまま費用だけかかる（回数の上限も、記録できないので効かない）。
    # ⚠ **確かめられなくても常駐は止めない**（`validate_config` と同じ扱い）。
    def check_database
      @database_behind = Database.behind
      if @database_behind
        # ⚠ 痕跡より先に（痕跡を書けなくても、理由はログと Sentry に残す）。
        error = Ginseng::ConfigError.new("database: schema is behind (#{@database_behind})")
        logger.error(daemon: app_name, error: error)
        report_error(error, daemon: app_name)
      end
      Heartbeat.record_database_behind(@database_behind)
      return nil
    rescue => e
      logger.error(daemon: app_name, error: e)
      return nil
    end
  end
end
