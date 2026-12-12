module Makoto
  # 曲データの運用操作。管理コンソールを作らない決定の帰結として、
  # 投入も確認も CLI から行う（台詞コーパスと同じ）。
  class TrackCommand < Thor
    include Package

    def self.exit_on_failure?
      return true
    end

    option :dir, type: :string, desc: '取り込み元のディレクトリ（既定は /track/dir）'
    desc 'import', 'seed/ の収集物（JSON）を投入する。何度実行してもよい'
    def import
      importer = TrackImporter.new(options[:dir])
      importer.exec.each {|key, value| puts "#{key}: #{value}"}
      importer.unused.each do |table, keys|
        warn "⚠ #{table}: 表に書いたのに 1 行も当たらない #{keys.size} 件: #{keys.join(' / ')}"
      end
      if importer.soundtrack_unavailable?
        # ⚠ **止めはしない**（`CV:` 名義の行は見分けられ、ほかの行は入っている）。次の取り込みで直る。
        warn '⚠ soundtrack: cure-api の歌手の一覧が引けなかったので、サントラ盤の歌手名義の歌は bgm のまま入っています（#497）'
      end
    rescue Sequel::DatabaseError => e
      warn "投入できませんでした。先に `rake migration:run` を実行してください: #{error_message(e)}"
      exit 1
    rescue Ginseng::NotFoundError => e
      warn "取り込み元が見つかりません: #{error_message(e)}"
      exit 1
    rescue Ginseng::ValidateError => e
      # ⚠ **名指しの表は確定の前に読む**（#317 → `TrackImporter#load_tables`）ので、ここでは何も入っていない。
      warn "表を読めないので、何も取り込んでいません: #{error_message(e)}"
      exit 1
    rescue SystemCallError => e
      # ⚠ **表がディレクトリ・権限が無いなど**（#483）。🔴 **素の backtrace にしない。**⚠ 表は確定の前に読み、
      # 取り込み元の JSON はトランザクションの中で読むので、どちらで落ちても何も入っていない。
      warn "読めないファイルがあるので、何も取り込んでいません: #{error_message(e)}"
      exit 1
    end

    desc 'stat', '投入済みの曲数を表示する'
    def stat
      tracks = TrackRepository.new
      report('全体', tracks, tracks.dataset)
      report('ライブ用', tracks, tracks.live)
    rescue Sequel::DatabaseError => e
      warn "読めませんでした。先に `rake migration:run` を実行してください: #{error_message(e)}"
      exit 1
    end

    # 🔴 **辞書へ載せるかを決めるのは人**（最初の何回かはオーナーに見せる・#565）。⚠ このコマンドはスプレッドシートにも
    # 判断済みの表にも書かない（書くのは人か、セッションが手で）。
    option :all, type: :boolean, default: false, desc: '判断済み・キャラクター名義・作品名も出す'
    desc 'singers', '歌手辞書（cure-api の /singers）に当たらない名義を、曲数の多い順に出す（#565）'
    def singers
      finder = SingerCandidates.new
      groups = finder.exec.group_by(&:kind)
      # 🔴 **/girls が引けなかったことは一覧の先頭で言う**（キャラクター名義の一部が候補に混ざる・#742）。
      puts '⚠ cure-api の /girls が引けませんでした。キャラクター名義の一部が候補に混ざっています' unless finder.girls_available?
      print_singers(groups)
      # ⚠ 判断済みの表に書いたのに曲データに出てこない名前は、消してよい合図（#565）。
      finder.unused_reviewed.each {|name| puts "⚠ 判断済みの表にあるが、曲データに出てこない: #{name}"}
    rescue Sequel::DatabaseError => e
      warn "読めませんでした。先に `rake migration:run` を実行してください: #{error_message(e)}"
      exit 1
    rescue Ginseng::ValidateError => e
      warn "判断済みの表が読めません: #{error_message(e)}"
      exit 1
    rescue Ginseng::GatewayError, Ginseng::ConfigError => e
      # 🔴 **辞書が引けなければ止める**（全員を候補に出して終了コード 0 にしない・#742）。
      warn "歌手辞書が引けませんでした: #{error_message(e)}"
      exit 1
    end

    private

    def print_singers(groups)
      groups.each do |kind, items|
        next unless options[:all] || kind == 'candidate'
        puts "## #{SingerCandidates::LABELS.fetch(kind)}: #{items.size} 件"
        items.each {|item| puts [item.count, item.name, item.example].join("\t")}
      end
    end

    # ⚠ 行数と曲数を必ず並べて出す。同じ曲が名義違いで複数行あるので、行数だけ見ると
    # 「8 時間の枠が埋まる」と誤解する（→ #13）。
    def report(label, tracks, records)
      puts "#{label}: #{records.count} 行 / #{tracks.dedupe_key_count(records)} 曲"
      tracks.count_by_kind(records).sort_by {|_, count| -count}.each do |kind, count|
        unique = tracks.dedupe_key_count(tracks.by_kind(kind, records))
        puts "  #{kind}: #{count} 行 / #{unique} 曲"
      end
      puts "  リンクあり: #{tracks.linkable(records).count} 行"
    end
  end
end
