# リポジトリ構成・台詞コーパスのスキーマ・Ruby の規約

> 2026-12-15 に `docs/CLAUDE.md` から分けた（#767）。本文の「上記」「下記」は、元の `docs/CLAUDE.md` の並びを指すことがある（節の名前で引く）。

## リポジトリ構成（0.1.0・#5 で作った骨組み）

**レイアウトは tomato-shrieker を踏襲する。**同じ ginseng アプリなので、置き場所を考え直す理由が無い。

| パス | 中身 |
| --- | --- |
| `app/lib/makoto.rb` | エントリポイント。Zeitwerk のローダ設定と初期化 |
| `app/lib/makoto/` | 本体。`cli/` と `daemon/` は Zeitwerk の `collapse` 対象で名前空間を作らない |
| `app/migration/` | Sequel のマイグレーション |
| `app/lib/makoto/model/` | データ層。リポジトリと投入（`QuoteRepository` / `MessageRepository` / `CorpusImporter` / `TrackRepository` / `TrackImporter`） |
| `app/lib/makoto/timetable.rb` | 投稿の枠の計算。⚠ **状態を持たず、進行位置は時刻から導出する**（→ 上記「投稿の欠落は詰めない」） |
| `app/lib/makoto/commentary_window.rb` | 🔴 **実況の窓**（`/commentary/windows`・#172 / #255）。🔴 **強い窓（日曜 08:30〜09:00）は、自分から出す枠が落ちていたら登録しない**／⚠ **弱い窓（夜実況・振り返り・MX 再放送）は投稿を止めず、起動ログ・`config:lint`・下見で警告する**（壊れた弱い窓も警告だけ・ライブの枠は `weak_exempt` で外す）。⚠⚠ 強い窓は `Scheduler#register` で落とす（⚠ **`Announcement#validate` と同じ判断** — **重なったことに人が気づくのは、話しているところへ定型文を差し込んだ後**）。⚠ **終わりは含まない**（09:00 ちょうどは窓の外） |
| `app/lib/makoto/posting_job.rb` | 枠に載せる投稿 1 本。**「いつ」＝ `Timetable` / 「何を」＝ `source` / 「どう」＝ここ**。⚠ **失敗しても例外を外に出さない**（→ 上記「投稿の欠落は詰めない」） |
| `app/lib/makoto/message_selector.rb` | 原稿の上書き機構（→ 下記）。⚠ **`PostingJob` の `source` としてそのまま渡せる**（原稿が無ければ nil＝通常の生成へ） |
| `app/lib/makoto/announcement.rb` | 11/1 からの予告投稿（#14）。⚠ **常駐が持つ最初の `PostingJob`**。日付は枠ではなく原稿が持つ（→ 下記） |
| `app/lib/makoto/live.rb` | バースデーライブ（#13）の 4 枠。⚠ **台本の type が `/message/anniversary` に無ければ起動時に落ちる**（`Announcement` と同じ判断） |
| `app/lib/makoto/setlist.rb` | 8 時間の並び。⚠ **抽選ではなく整列**（→ 上記「ライブの並びは抽選ではなく整列」） |
| `app/lib/makoto/cover_selector.rb` | ゲストコーナーの選曲。⚠ **こちらは母集合を絞ってから引く**（本編とは別軸）。⚠⚠ **0 件になる経路すべてに警告を置く** |
| `app/lib/makoto/live_program.rb` | 進行の枠に載せる中身。⚠ **枠の番号から `Setlist` の 1 項目を引くだけ**（状態を持たない） |
| `app/lib/makoto/morning.rb` / `morning_source.rb` | 朝挨拶（#17）の枠と本文。⚠ **定型挨拶はコード側が付ける**（→ 上記「朝挨拶は…」） |
| `app/lib/makoto/birthday.rb` / `birthday_source.rb` | 誕生日のお祝い（#31）の枠と本文。対象は cure-api の `/girls` から毎日引く。⚠ **`#生誕祭` 系のタグはコード側が付ける**。見送ったことは `makoto status` の warning に 24 時間残す |
| `app/lib/makoto/song.rb` / `song_source.rb` | 日常の曲紹介（#16）の枠と本文。⚠⚠ **曲は抽選・前置きは順送り**（→ 上記「曲紹介は…」） |
| `app/lib/makoto/rotation.rb` | 用意した原稿を通し番号で順に送る規則（#223）。🔴 **朝挨拶と曲紹介が同じものを使う**（⚠⚠ **同じ規則を 2 箇所に書かない** → #183） |
| `app/lib/makoto/model/track_fixes.rb` | 曲名の訂正表（#58）と `kind` の分類を正す表（#304）の読み込みと検査。⚠ **`TrackImporter` から分けた**（#317・クラスの長さ）。⚠ **当て方は `TrackImporter` のまま** |
| `app/lib/makoto/song_slot_presenter.rb` | `makoto song slot` の表示。⚠ **`SongCommand` から分けた**（#314・クラスの長さ） |
| `app/lib/makoto/track_lottery.rb` | `kind` で重み付けした曲の抽選（#11）。⚠ **普段用は BGM が 53%** なので一様には引かない（→ [track-corpus.md](track-corpus.md)） |
| `app/lib/makoto/model/track_aliases.rb` | 同じ曲だが表記が違うものの表（#123）。🔴 **訂正表と別物** — **あちらは片方が誤記なので曲名を直し、こちらはどちらも正しいので鍵だけを揃える**（⚠⚠ **投稿に出る曲名は変えない**）。⚠ **読み仮名を持っていないので規則では解けず、数え上げた組を名指しで寄せる** |
| `app/lib/makoto/model/music_videos.rb` | MV のある曲の表（#498）。日常の曲紹介だけが音源のリンクの代わりに MV のリンクを出す。⚠ **突き合わせは `dedupe_key`**・同じ曲の 2 行と鍵の空の名前は落とす（#561） |
| `app/lib/makoto/model/soundtrack_song.rb` | サントラ盤に入っている歌を名義で見分けて `bgm` から外す規則と、`vocal` の短縮版を `tv_size` に移す規則（#497） |
| `app/lib/makoto/model/track_url.rb` | 公開してよい曲の URL の線（#283）。⚠ **取り込み・抽選（`linkable`）・MV の表の 3 か所が同じ線を使う**（#558） |
| `app/lib/makoto/model/track_unused_report.rb` | 表に書いたのに 1 行も当たらないものを、取り込みの後に残す。⚠ **`TrackImporter` から分けた**（クラスの長さ） |
| `app/lib/makoto/model/spoken_tracks.rb` | 歌ではなく語りのトラックの表（#298）。🔴 **表が言うのは事実だけ**で、曲紹介は共通の前置きだけを付ける。⚠⚠ **枠ごとに読み直す**（#275 の轍を踏まない） |
| `app/lib/makoto/track_history.rb` | 最近出した曲を避ける規則（#41）。🔴 **鍵は `track.id` ではなく `dedupe_key`**（⚠ **同じ曲が名義違い・盤違いで複数行ある**）。⚠⚠ **外すのは `kind` を選んだ後**（**先に外すと重みの分母が動く**）。⚠ **書くのは実際に投稿できたときだけ**（→ `PostingJob#notify`・**下見は履歴を汚さない**） |
| `app/lib/makoto/model/track_history_repository.rb` | 履歴の行の出し入れ（#41）。⚠ **判断は持たない。**⚠⚠ **並びは `posted_at` ではなく `id`**（**同じ秒に 2 行入ると順序が決まらない**） |
| `app/lib/makoto/script_rotation.rb` | 原稿を枠の順に頭から消化する `source`。⚠ **1 日に何本も出す枠で `MessageSelector` の乱択を使わないための層** |
| `app/lib/makoto/hashtag_source.rb` | 本文の最終行にハッシュタグを足す `source`（#64）。⚠ **原稿の側に書き足さない**（曲の投稿は原稿ではないので、書き足す形にすると曲だけ付かない）。⚠⚠ **本文が無ければタグも出さない**。⚠ **組み立ては上流の `Ginseng::Fediverse::TagContainer`**（本文に既にあるタグは足さない・#124） |
| `app/lib/makoto/script_importer.rb` | ファイルに書いた原稿を `message` へ取り込む（#50）。⚠⚠ **原稿は DB の行で git 管理下に無い**ので、これが無いと `bydo` に入れた台本が本番へ運ばれない |
| `app/lib/makoto/track_presenter.rb` | 曲 1 本ぶんの投稿本文。⚠ **画像を添付せず URL を貼る**（→ 上記）。日常の曲紹介（#16）も同じ形を使う |
| `app/lib/makoto/service/mastodon_service.rb` | 投稿の口。⚠⚠ **モロヘイヤを経由するかをここで決める**（`/mastodon/mulukhiya` → `X-Mulukhiya`・#124）。⚠ **恒久的な失敗と一時的な失敗を分けて上げる**（#7）。⚠ **`verify_credentials` は常に直** |
| `app/lib/makoto/mention_listener.rb` | メンションの受信（SSE・#29）。受けたものを `ChatResponder` に渡す |
| `app/lib/makoto/mention_catch_up.rb` | 繋ぎ直したときと起動時に、取りこぼしたメンションに追いつく（#610） |
| `app/lib/makoto/chat_responder.rb` / `chat_gate.rb` / `chat_skip.rb` / `chat_owner_notice.rb` / `chat_opt_out.rb` | チャットボットの返事の流れ（#18）。応答してよいかの門（#510）・見送りの判定・オーナーへの知らせ・「話しかけないで」の受け止め（#782）。🔴 **門は LLM を呼ぶ前に通す** |
| `app/lib/makoto/outreach_worker.rb` | 自分から話しかける常駐のスレッド（#783）。10 分おきにホームを見て、門 → 絞り込み → LLM → 投稿。🔴 **既定は閉じていて、開けてもまず下書き**（オーナーへ DM） |
| `app/lib/makoto/outreach_gate.rb` | 自分から話しかける門（#780）。上限・間隔と、候補から 1 件の選び方。🔴 **既定は閉じている**。⚠ 返事の門と違い、決まった文を返さない |
| `app/lib/makoto/outreach_candidates.rb` | 自分から話しかける候補の絞り込み（#779・設計は #739）。⚠ **LLM を呼ばず、投稿も記録もしない** |
| `app/lib/makoto/chat_model.rb` / `chat_usage.rb` / `chat_thread.rb` | 返事を LLM に作らせる口と、費用の見積もり、渡す会話の組み立て。⚠ **呼ぶかどうかは決めず、投稿もしない** |
| `app/lib/makoto/chat_memory.rb` / `chat_news.rb` / `chat_song_facts.rb` | 返事の前に渡す材料（最近の自分の投稿・ニュースの見出し・会話に出た曲の名義） |
| `app/lib/makoto/chat_tools.rb` / `chat_cure_lists.rb` / `chat_precure.rb` / `chat_themes.rb` / `chat_tool_notes.rb` / `chat_article.rb` | 返事の途中でモデルが引く道具（#623）と、その中身（cure-api の一覧・プリキュア・曲の役割・調べきれなかったことの知らせ・記事の本文） |
| `app/lib/makoto/daemon/database_check.rb` | 起き上がったときに DB に繋ぎ、版がコードより古くないかを確かめる（#839） |
| `app/lib/makoto/health_database.rb` | DB の版が古いまま起き上がったことの warning（#839） |
| `app/lib/makoto/health_outreach.rb` | 自分から話しかける側の見回りが落ち続けていることの warning |
| `app/lib/makoto/chat_context.rb` | 返事の前に Mastodon から引くもの（祖先・自分の ID）と、その締め切り（#818） |
| `app/lib/makoto/chat_lookup.rb` | 返事の途中で引く外の口の待ち方（短く待ち、再送しない・実際の時間で締め切る・#680 / #803） |
| `app/lib/makoto/impressions.rb` | 他の作品のプリキュアへの感想（#762）。原稿は `makoto-scripts` の `chat/impressions.yaml` |
| `app/lib/makoto/service/cure_api_service.rb` | cure-api の口（`/singers`）。⚠ **落ちてもライブは止めないが、黙って素通しもしない** |
| `app/lib/makoto/rehearsal_report.rb` / `rehearsal_presenter.rb` | リハーサルのログを後から集計する（#110）と、その本文を組む。🔴 **リリース手順 4 の合否そのもの**（`red?` → 終了コード）。⚠ **数える側と組み立てる側を分けてある**（🔴 **2026-09-19 に分けた** — **数える側が `Metrics/ClassLength` の上限ぴったりで、`red?` に 1 行足せなくなっていた**）。⚠⚠ **組み立て側は public な口だけを読む**ので、**数え方を変えても壊れない** |
| `app/lib/makoto/heartbeat.rb` | ハートビートの痕跡（`tmp/run/heartbeat.json`）。⚠ **監視が見るのはログではなくこれ** |
| `app/lib/makoto/database.rb` | SQLite への接続口。🔴 **PRAGMA はここに置く**（#80 の緑 5）。⚠⚠ **常駐が別に張っていた接続は誰も使っておらず、WAL も `busy_timeout` も効いていなかった** |
| `app/lib/makoto/health.rb` | 常駐の健全性。⚠ **`makoto status` の中身であり、監視が叩く口**（→ 上記「死活監視」） |
| `app/lib/makoto/process_identity.rb` | 「その pid は本当に常駐か」を argv から確かめる規則。⚠⚠ **孤児の判定（`Health`）と常駐自身の `alive?`（`MakotoDaemon`）が同じものを見る** |
| `app/lib/makoto/monitor/monitor_app.rb` | 監視が叩く HTTP の口（`/healthz`）。⚠ **`Health` を写すだけ**（→ 上記「監視の口は HTTP で外から叩く」） |
| `app/lib/makoto/monitor/monitor_server.rb` | その口を常駐の中で起こす（`Puma::Server`）。⚠ **別プロセスにしない** |
| `seed/` | 曲データ（iTunes 収集物）と収集スクリプト。⚠ **`makoto track import` の取り込み元**（→ [track-corpus.md](track-corpus.md)） |
| `app/task/` | rake タスク（`config:lint` / `migration:run` / `test` / `bundle:*`） |
| `bin/makoto` | 運用操作の CLI（Thor）。管理コンソールの代わり |
| `bin/makoto_daemon.rb` | 常駐プロセス。`start` / `stop` / `restart` / `status` |
| `config/application.yaml` | 既定値。**バージョンはここが正本**（`/package/version`） |
| `config/local.yaml` | 秘密情報。gitignore 対象。雛形は [config/local_sample.yaml](../config/local_sample.yaml) |
| `config/schema/base.yaml` | 設定の JSON Schema。`rake config:lint` が使う |
| `test/` | テスト。`rake test` が全部読む |
| `tmp/` | pid（`pids/`）・SQLite（`db/`）・キャッシュ（`cache/`）・常駐の痕跡（`run/`）。中身はコミットしない |

- 🔴 **設定と名指しの表（別名表・`/live/setlist/shared_songs`）の読み直しは再起動**（#483）。⚠ **常駐は起動したときの値をクラスやインスタンスにメモする**（`TrackImporter.default_aliases` / `LiveProgram#shared_keys`）ので、**書き換えただけでは効かない**（⚠ **枠ごとに読み直す `TrackHistory` / `SpokenTracks` は別**）
- **ログは syslog に出る**（ident は `makoto2`。`journalctl -t makoto2`）。ginseng の Logger が JSON 1 行で吐く
- 🔴 **「平常日のログ」と「壊れた日のログ」が同じにならないようにする**（2026-08-16・#80 の黄 9）。⚠ **ライブの 4 枠は毎日空回りする設計**なので `no text` が毎日出ており、⚠⚠ **11/4 に 160 枠が全滅しても平常日と 1 文字も変わらなかった**（実測 1 日 171 行）
  - ⚠ **枠が黙ったこと自体は `debug` に落とす**（`/logger/level` = `info` なので既定では出ない）。**空回りは異常ではない**（→ 上記「原稿の上書き」）
  - ⚠⚠ **「出るべき日に出なかった」は中身を知っている側が言う** — **`LiveProgram#call` がライブ当日の枠で本文を作れなければ `warn`**。⚠ **そこまで来ているということは「ライブ当日で、枠の中」**なので、**本文が無いのは原稿が無いのではなく壊れている**
  - ⚠ **例外にはしない**（1 枠の異常で残りの 8 時間を落とさない）
  - ⚠ **枠ごとの空回りを追いたいときは `/logger/level` を `debug` に下げる**
- 🔴 **`logger.warn` は出口の scrub / マスクを通っていなかった**（2026-08-16・#97）。⚠⚠ **上流（`Ginseng::Logger`）が上書きしているのは `info` と `error` の 2 つだけ**で、⚠ **残りは `Syslog::Logger` の実装がそのまま走る** — **実測で `token` が平文で出た**。⚠ **`Makoto::Logger` で `warn` / `debug` / `fatal` も出口に通した**（「出口 1 つに置けば渡し方の規約を覚えなくてよい」という #82 の前提が、`warn` では成立していなかった）
- 🔴 **秘密情報のマスクの正本は上流の合成**（`Ginseng::Masking#mask_fields` ＝ **gem の既定 ＋ `/logger/mask_fields`**・2026-09-04・#216）。⚠⚠ **設定ファイル単独ではない** — **上流 `ginseng-core#586` で、設定は既定を置き換えるのではなく合成するものになった。**⚠ **`makoto config` の伏せ字（`Config#secure_dump`）も同じ合成を見る**（⚠⚠ **ここが `/logger/mask_fields` だけを見ていたあいだ、ログは 10 件落とすのに CLI は 7 件しか落とさなかった**）。⚠ **設定が読めなくても空にはならない**（上流の既定 9 件へ倒れる）
- **`bin/makoto_daemon.rb` が標準出入力を `/dev/null` に落とすのは `start` / `restart` のときだけ。** 常駐時の `Errno::EPIPE` は避けつつ、`stop` / `status` の出力は監視やスクリプトから読めるようにしてある
- **スケジューラはハートビートを 1 本持つ**（`/scheduler/heartbeat/interval`）。登録した投稿の数を一緒に出すので、「常駐しているが何もしていない」状態が検知できる
- ⚠⚠ **枠ごとにジョブを登録しない。**ライブは 8 時間で 240 枠あり、枠の数だけ登録すると日をまたぐたびに登録し直すことになる（＝進行位置を状態として持つのと同じ）。**`/scheduler/tick` の間隔で叩き、そのつど「いま枠の頭か」を時刻から計算する。**⚠ **枠の間隔は tick より長いこと**（短いと 1 回の叩きが複数の枠に跨がって取りこぼす。`PostingJob` が起動時に弾く）
- ⚠⚠ **枠の頭を拾う幅は tick と別に持つ**（`/scheduler/tolerance` = 30s・2026-08-16・#90）。⚠ **同値だと拾えるのは tick が `[枠の頭, 枠の頭+tick)` に落ちたときだけで、余裕が構造的にゼロ**になる。⚠⚠ **ライブの枠間隔 180 秒は tick の 10 秒の整数倍なので、位相ずれは 160 枠すべてに同じように効く**（1 枠だけの事故にならない）。⚠ **広げても二重投稿にならない**（同じ枠は 1 回しか処理しない → `PostingJob#claim`）。🔴 **以前はここを冪等キーに任せていたが、実機で成立していなかった**（#109・下記。⚠ **上流は `v4.7.2` で直ったが、任せ方は戻さない**）
- ⚠⚠ **HTTP のタイムアウトは `Makoto::HTTP` の側で渡す**（#90）。⚠ **`Ginseng::HTTP` が HTTParty に `timeout:` を渡すのは `upload` だけ**で、⚠⚠ **`get` / `post` の実効は Net::HTTP 既定の 60 秒**だった。**再送 3 回と合わせて 1 本の投稿が最悪 182 秒 ＝ ライブの枠間隔とほぼ同じ**。⚠ **上流にも起票した**（`pooza/ginseng-core#514`）が、⚠⚠ **利用者が 2 つになった**（→ #37）ので**先に自分の箱で塞ぐ**
- ⚠ **投稿の冪等キーは枠の頭の時刻から作る**（`{名前}-{枠の時刻 UTC}`）。⚠⚠ **同じ枠なら本文が変わっても同じキー**（抽選をやり直してもキーが動かない）
  - 🔴 **#109 の「実機で畳めていない」は上流の不具合で、Mastodon [`v4.7.2`](https://github.com/mastodon/mastodon/releases/tag/v4.7.2) で直った**（🔴 **2026-09-19 に裏取りした** ＝ #278）。⚠ **`PostStatusService#with_idempotency` が `with_redis_lock` のブロックの中から `return idempotency_duplicate` していた**ので、⚠⚠ **重複は正しく検出できているのに応答が 500 になっていた**（上流 [`#40439`](https://github.com/mastodon/mastodon/pull/40439) / `e7cf257`。**いまは `IdempotencyError` を上げて外側で受け、初回の status を 200 で返す**）。⚠ **稼働中の版はステージング・本番とも `4.7.2`**（2026-09-19 実測）
  - ⚠⚠ **#109 が「噛み合わない 2 つの観測」と書いた謎も、これで説明が付く** — 🔴 **ライブ経路（500 が出た側）は `X-Mulukhiya` を付けていたので Mastodon 直で、キーが保たれていた**（#124 で判明した迂回そのもの）。⚠ **手で打った素の POST はヘッダを付けないのでモロヘイヤ経由**で、**当時のモロヘイヤ（5.34.0 より前）がキーを落としていた**ため畳まれず別々の status になった。⚠⚠ **同じ「同じキーで 2 回」が、経路の違いで逆の結果に見えていた**（🔴 **いまは両経路とも中継するので、この非対称はもう作れない** ＝ 実機での再現は不可）
  - ⚠ **「同じキーの 2 通目」をどう数えるかは、上流の修正で決着した** — **2 通目は 200 で初回の status が返るので、`validate_status` を通って成功として数える**（⚠⚠ **`Heartbeat` の偽の失敗は起きない**）。🔴 **ただし曲紹介では履歴だけがずれる** — ⚠⚠ **`SongSource#drawn` はプロセス内の記憶**なので、**再起動をまたいで同じ枠が再実行されると 2 曲目を引き直し、投稿は 1 曲目のまま、`track_history` には 2 曲目が入る。**⚠ **窓を閉じるのは再起動の門**（→ リリース手順の「いま再起動してよいか」）
- 🔴 **「Mastodon 側が畳む」を当てにしない**（2026-08-19・#109）。⚠⚠ **実機は同じキーの 2 通目を畳まず 500 を返した**（`bydo` → `st2`・6 枠すべて）。⚠ **素の POST では逆に畳まれず別々の status ができる**という、噛み合わない 2 つの観測がある（応答ボディは `Ginseng::GatewayError` が捨てるので読めない → #101）。🔴 **プロセス内の重なりは `PostingJob#claim` が塞ぐ** — **「その枠は処理した」をプロセス内だけ覚える。**⚠ **キーに残っている仕事は再起動をまたぐ重なりだけ**（最後の砦としては残す）
- ⚠⚠ **常駐の開始直後に 1 回叩く**（`Scheduler#schedule_posts`・2026-08-08・#47）。`every` は最初の間隔を待つので、これが無いと**枠の頭 ＋ tolerance の内側で再起動した枠が落ちる**。⚠ **位置の計算は正しいのに、再起動直後にそれを呼ぶ機会が無い**という形で「落ちて戻ってきても位置がずれない」が最後の 1 行で効いていなかった。⚠ **投稿済みの枠をもう一度処理しても 1 通で済む**（`PostingJob#claim` が同じ枠を二度叩かない → #109）ので、叩いて困る経路は無い
- ⚠⚠ **繰り返しの登録が先、初回の tick が後。**初回の tick は投稿を伴うので **HTTP の再送で秒単位に伸びうる**。⚠ **逆順にすると、伸びている間に次の枠が tolerance ごと過ぎて落ちる**（ライブの枠は 2 分間隔）
- ⚠ **`bin/makoto_daemon.rb start` は前景で走る。**背景化するのは `restart`（`fork` ＋ `setsid` ＋ `detach`）。**デプロイ・監視から起動するときは `restart` を使う**（→ #15）

## 台詞コーパスのスキーマ（0.1.0・#8）

旧 DB のダンプ（`var/corpus/*.json`）を SQLite に投入する。**人手で付いたメタ情報が資産の本体**なので、列を減らさずに移す（→ [makoto-legacy.md](makoto-legacy.md)）。

| テーブル | 中身 | 実データの行数 |
| --- | --- | --- |
| `form` | 変身前後の別（キュアソード / 剣崎真琴 / ちびキュアソード） | 3 |
| `series` | 台詞の出典作品。`cure_api_key` で cure-api と繋ぐ | 7 |
| `quote` | 本編の台詞 | 956（**応答可 561**） |
| `message` | 前もって用意した原稿 | 388 |
| `message_season` | 原稿の季節指定を月ごとに展開したもの | 196 |

```sh
rake migration:run
bin/makoto corpus import   # 何度実行してもよい
bin/makoto corpus stat     # 件数を確認する
```

- **旧 DB の id をそのまま主キーにする。** `INSERT OR REPLACE` で上書きするので投入は再実行可能。**取り込み元に無い行は消さない**ので、後から CLI で足した原稿を投入が消すことはない
  - ⚠⚠ **例外は `MessageRepository::DROPPED_TYPES`**（2026-08-27・#60。`CorpusImporter::SKIP_MESSAGE_TYPES` が参照する）。🔴 **落とすと決めた type（いまは `birthday`）は、既に入っている行も投入のたびに消す** — ⚠ **取り込まないだけでは、稼働中の箱の DB に残り続ける**（`bydo` に 23 件入っていた）。⚠ **手で消して回る手順を作らないため**
  - 🔴 **消す側を持ったら、書ける口も同じ定数で塞ぐ**（`MessageRepository#create` / `#upsert` が `ValidateError`）。⚠⚠ **片方だけだと「CLI で足せるのに次の投入で黙って消える」**という形になる（Codex の指摘・PR #207）
- ⚠ **応答に使ってよい台詞は `QuoteRepository#respondable` からしか引かない。** `exclude`（完全封印 106 件）と `exclude_respond`（投稿専用 289 件）は人手で付いた判断で、**再取得できない**（スナップショットが 2026-02-13 で止まっている）
- **3 区分の判断基準が実測で判明した**（2026-07-31）。⚠ **`exclude_respond` は「敵対的かどうか」ではなく「宛先があるかどうか」で付いている。**

  | 区分 | 件数 | 平均 | 疑問符 | 「あなた」 | 正体 |
  | --- | --- | --- | --- | --- | --- |
  | **応答可** | 561 | 12.4 字 | 23% | 4.1% | **誰に向けても成立する発話**。短く、問いかけを含み、会話に返せる |
  | **投稿専用** | 289 | 24.3 字 | 18% | **11.1%** | **特定の相手・場面に宛てた台詞**。⚠ 無関係な人に返すと**文脈の無い当てつけ**になる |
  | **封印** | 106 | 13.4 字 | **0%** | 1.9% | **変身・名乗りの口上**（`！` 99% / `ソード` 69% / `ラブリンク` 14%）。会話にも投稿にもならない |

  **仇敵だったレジーナへの台詞 21 件は、封印 0・投稿専用 13・応答可 8。**完全に封じるのではなく「相手に向けない」で処理されている。**他アカウントに喧嘩を売らないための指定**であり、その一般形が「宛先のある台詞を無関係な人に返さない」。⚠ **新しい台詞に区分を付けるとき（#27）はこの基準に従う。**
- **`series.name` はプリキュアの情報の正本ではない。** ダンプ由来の文字列を移しただけで、正本は cure-api。`cure_api_key` は**作品名ではなく旧 id で対応**させてある（名前で引くとコードに作品名を書くことになり、正本が 2 つに割れる）。⚠ **劇場版・オールスターズ（旧 id 3〜7）は cure-api の `/series` に無いので key が null。** 足りない情報は MAKOTO 側に抱え込まず cure-api を伸ばす
- **`message.data` の `{"season": [6,7,8]}` は月ごとの行に展開する。** json を解かずに「6 月の朝挨拶」がただの `WHERE` で引ける。旧実装の原稿選択は「特定日 → 季節 → 無指定」の 3 段構えで、どう落とすかは #12 で決める
- ⚠ **`message` テーブルの本文カラムは `quote` と同じ `body`。**⚠⚠ **取り違えやすいのは取り込み元の側**で、**旧 DB のダンプは `message` というキーで本文を持つ**（`CorpusImporter` が `body: row[:message]` で移している）
- **`message` 388 件の `type` 内訳は `morning` 237 / `template` 109 / `birthday` 23 / `calling` 13 / `holiday` 6**（各 type の中身は [makoto-legacy.md](makoto-legacy.md) が正本）。✅ **128 件の仕分けは 2026-08-05（#12）に済んだ** — ⚠⚠ **`template` 109 件と `calling` 13 件は全件が `%s` を含む穴埋めテンプレートで、原稿ではない**（そのまま投稿すると `%s` が出る）。原稿として使えるのは `morning` / `holiday` の **243 件**（🔴 **`birthday` 23 件は 2026-08-27 に落とした**・#60・下記）
- 🔴 **`birthday` 23 件は取り込みごと落とした**（2026-08-27・#60）。⚠⚠ **用途をライブの台本が吸収している** — **11/4 は 8 時間のライブ当日**で、⚠ **旧 `birthday` は進行を持たない静的な宣言**（「届くかな、わたしの歌。」）なので **8 時間のどこに置いても同じものになる。**🔴 **実測では 23 件のうち 12 件が `morning` と本文が完全一致・5 件がほぼ同一で、固有なのは 6 件だけ**（⚠⚠ **その 6 件はすべて「歌を語る」宣言**）。⚠ **`month` / `day` / `feature` が全行 NULL で日付で引ける作りになっていなかった**ため、**11/4 という日付は `/message/anniversary` に持たせていた**（#12）が、✅ **その登録も同時に外した**
- ⚠ **`quote.remark` は 35 件だけ付いた第 3 のメタ情報。**⚠ **意味が 2 系統に混在している。**

  | 値 | 意味 | 件数 | 応答可 | 平均 |
  | --- | --- | --- | --- | --- |
  | `岡田` / `六花` / `ありす` | **相手** | 11 | 6 | 21.5 字 |
  | **`歯親`** | **場面**（35 話の歯科ワード。「歯」＋「親知らず」で、叫んでいるのは敵なので本文に `親` は 0 件） | **24** | **22** | **22.0 字** |

  ⚠ **どちらも「この台詞は文脈に縛られている」印**として読めるが、`exclude_respond`（宛先がある）とは**別軸**。⚠ **`歯親` 24 件は応答可の平均の約 1.8 倍の長さで、22 件が応答可のまま残っている** — 宛先は無いが場面に強く縛られている類型で、**#19 の選抜で別扱いにする余地がある**（35 件なので目視可能）
- **`account`（393 件）と `fairy`（62 件）は取り込まない。** 前者は引き継がないと決めた好感度モデルのデータ、後者は妖精の語尾で MAKOTO 本人の口調ではない。⚠ **妖精を扱いたくなったら MAKOTO ではなく cure-api 側**（→ 上記「プリキュアの情報は cure-api から REST で取る」）
- **外部キーは効く。**⚠ **SQLite 本体の既定は OFF だが、Sequel の SQLite アダプタが既定で ON にする**（5.106 で実測。`busy_timeout` も既定 5000）。`Database.connect` の `PRAGMA foreign_keys = ON` は**上流の既定に依存しないための明示**であって、無いと壊れるわけではない
- ⚠ **`var/` はコミットしない。** 台詞は第三者の著作物なので、**テストの fixture にも実データを置かない**（[test/fixture/corpus/](../test/fixture/corpus/) は作り物）。したがって**件数一致の確認は CI ではなく `corpus stat` で手元で行う**

### Ruby（RuboCop）

モロヘイヤ・tomato-shrieker と同じ方針を引き継ぐ。

- **`Layout/EndAlignment: EnforcedStyleAlignWith: variable`** — 見栄えのための位置揃えを自動検出する（下記のインデント方針）
- **`Style/RedundantReturn: Enabled: false`** — 暗黙の return を使わない方針と衝突するため無効化する
- 収集スクリプト（[seed/](../seed/)）は Python のまま残してよい。RuboCop の対象外

言語に依存しない規約:

- **インデントは常に論理的な 2 スペース。** 見栄えのための位置揃え（代入の右辺に制御式を置いて深くインデントする等）は使わない。インデントの深さはコードの論理構造だけを反映する
- **暗黙の return を使わない**（Ruby を選ぶ場合、メソッド末尾でも `return` を省略しない）
- **lint / test を「環境が壊れている」で迂回しない。** 依存導入・環境修復をしてから必ず実行する。「CI が見るから」でローカル実行を省略しない
- **機能追加・バグ修正には対応するテストを書く**（CI で実行可能な範囲で。外部 API 依存のテストは無理に書かなくてよい）
- ⚠ **WebMock は `require` だけでは有効にならない。`WebMock.enable!` を呼ぶまで、`stub_request` も `disable_net_connect!` も無言で素通りする。** MAKOTO は投稿するボットなので、これを忘れるとテストが**実サーバーに書き込む**（2026-07-30 に実際にステージングへ 10 通投げた）。`TestCase#setup` で有効化し、**「stub していないリクエストが `WebMock::NetConnectNotAllowedError` になる」こと自体をテストする**
- ⚠ **再送する経路で外部へ書き込むときは冪等キーを持つ。** MAKOTO は無人で投稿し続けるので、`HTTP#retryable?` の再送は「投稿が二重に出る」経路でもある（Mastodon が受理した後に応答だけ失われると、再送が同じ投稿をもう 1 つ作る）。1 回の論理的な投稿につき `Idempotency-Key` を 1 つ作り、**全試行で使い回す**。テストは「キーが付いている」ではなく**「同じキーが全試行で飛ぶ」**ことを見る（前者では 3 通投稿される事故を検知できない）
- **運用上必須の設定は JSON Schema の `required` に入れる。** 親キーだけを `required` にしても、中身が欠けた設定は `rake config:lint` を通り抜け、その設定を使う瞬間に初めて落ちる
- ⚠⚠ **URL は `format: uri` ではなく `pattern: '^https?://'` で要求する**（2026-08-18・#35）。⚠ **`Ginseng::Config#errors` は `validate_formats` を渡していない**うえ、⚠⚠ **渡しても json-schema の `uri` は RFC 3986 の相対参照を許すので `これはURLではない` すら通る**（実測。弾けるのは `::::` のような構文破綻だけ）
  - 🔴 **`format: uri` が書いてあることで守られているように見えるのが、いちばん困る形**（→ 下記「fail-open な `rescue` の内側で設定値を読まない」と同じ「守っているつもりで無防備」）。⚠ **`mastodon.url` の `htps://` は投稿しようとした瞬間まで分からなかった**
  - ⚠ **`pattern` は「`http(s)` で始まるか」しか見ない。**「URL として妥当」を保証していると読まないこと（狙いは typo を弾くこと）
  - ⚠⚠ **根は `ginseng-core` の共通コードなので、症状は利用アプリ 2 つに出ている**（`pooza/ginseng-core#516` ／ 同じ穴が `pooza/tomato-shrieker#1461`）。⚠ **`pooza/ginseng-core#514` と同じく先に自分の箱を塞いだ**（→ #37）。**上流が format を実効化する側に倒しても `pattern` は冗長になるだけなので消さない**
- ⚠⚠ **省略できる設定は `optional_config` で読む。素の `config[]` を使わない**（2026-08-15・#77）。⚠ **`Ginseng::Config#[]` はキーが無ければ例外を上げる**（既定値へのフォールバックが無い）ので、**「設定を消せば止まる」と説明した設定を素で読むと、消した瞬間に落ちる**
  - ⚠⚠ **`rake config:lint` は通る**（schema が必須にしていないため）。**使う瞬間まで分からない**
  - ⚠ **落ち方が 2 通りに分かれるのが厄介** — **起動時に読むもの**（`/live/hashtag`）は常駐が起動せず監視が拾えるが、⚠⚠ **枠の中で読むものは `PostingJob` の rescue に飲まれ、「登録ジョブ 5 で健全」のまま 160 枠が沈黙する**
  - ⚠ **`rescue` で受けない。**キーの有無だけを見て、⚠⚠ **値を読む側の失敗は握り潰さない**（`rescue` にすると設定パスの typo が同じ穴に落ちる → 上記「fail-open な rescue の内側で設定値を読まない」）
  - ⚠ **テストは「キーはあるが空」ではなく、本物の「無い」を見る**（`test/optional_config.rb`）。⚠⚠ **旧 `test_excludes_nothing_without_the_setting` は名前に反して空配列しか見ておらず、素通ししていた**
- **fail-open な `rescue` の内側で設定値を読まない。** 設定パスの typo が例外として飲まれ、ガードが恒常 no-op になる（モロヘイヤで実際に踏んだ「守っているつもりで無防備」という静かな穴）。ガードのパラメータは定数化するか rescue の外で評価し、**「実際にブロックする」正テストを必ず書く**
- ⚠ **例外メッセージを埋め込むときは `error_message` を通す。** Sequel / SQLite の例外は **ASCII-8BIT** で上がるので、台詞のような非 ASCII を含む SQL が失敗すると `"...: #{e.message}"` が `Encoding::CompatibilityError` になる。**エラー処理そのものが落ちて本当のエラーが隠れる**（無人で動くボットでは誰も気付けない）
  - ⚠⚠ **ログの側は覚えなくてよい。**`Makoto::Logger#create_message` が**出口 1 つで scrub する**ので、`logger.error(error: e)` はどこから呼んでも安全（2026-08-15・#79）。⚠ **`error_message` は「例外を文字列に埋める」ため、こちらは「ログに出す」ため**で経路が違う（`raise "...: #{error_message(e)}"` はログを通らない）
  - 🔴 **直す場所を「呼び出し側 6 箇所」にしなかった理由** — ⚠ **7 箇所目が生えた瞬間に破れる**うえ、⚠⚠ **破れても静かに壊れる**（テストが落ちるのは、その新しい呼び出しに不正なバイト列が来たときだけ）。**規約で守るより、通り道を 1 つにする**
  - ⚠⚠ **キーも見ること。**値だけ直すと、**壊れたキーを持つ Hash がそのまま出口を抜け、syslog の `String#strip` で落ちる**。⚠ **`to_json` は不正なバイト列をそのまま通す**ので、そこでは止まらない（⚠ **`symbolize_keys` 自体は落ちない** — ActiveSupport が `key.to_sym rescue key` で握る）
  - 🔴 **秘密は出口でもう一度落とすこと**（`Logger#drop_secrets`）。⚠⚠ **`Ginseng::Logger#create_message` は内部で例外を握ると、渡された Hash をマスクを通さずにそのまま返す** — ⚠ **実際に踏むのは `backtrace` を持たない例外**（`raise` していない例外を `error:` に渡した形）。⚠⚠ **しかも #79 の scrub がこれを悪化させた** — **修正前は syslog で落ちて「ログごと消えて」いたものが、出力できるようになった結果、秘密がそのまま書かれる。「ログが消える」を「秘密が漏れる」に変えていた**（2026-08-15 実測・#82 のレビュー指摘）。⚠ **安全網を足すときは「何が出せるようになったか」を数える**
  - ⚠ **マスクの設定が無いときは既定のリストへ倒す。**⚠⚠ **マスクしない方向へは倒さない**（設定の不備で秘密が平文に戻るほうが事故が大きい）
  - ⚠ **「不正なバイト列の Symbol は作れない」で済ませない**（2026-08-15 に一度これで落ち残した）。**`String#to_sym` が `EncodingError` を上げるのは不正なバイト列のときだけ**で、⚠⚠ **Windows-31J のように「別の符号化として妥当」な文字列は、その符号化を持ったまま Symbol になれる**
  - ⚠ **踏むのは「壊れた／切り詰められたバイト列」**（`Net::HTTPBadResponse` の `wrong status line: "..."` など）。**ASCII-8BIT でも中身が妥当な UTF-8 なら落ちない**ので、Sequel の例外では踏まない。⚠⚠ **確率は低いが、踏むと `logger.error` 自身が再送出し、`Scheduler#tick` の rescue も貫通して stderr へ抜け、`bin/makoto_daemon.rb` が `/dev/null` に落とすので 1 行も残らなかった**
  - ✅ **値の文字列に埋まったトークンも落ちる**（🔴 **2026-09-19 に記述を実測へ直した** ＝ #353）。⚠ **`mask` は String を `mask_urls_in` へ通し、`mask_url` が `access_token` などのクエリを落とす**（`ginseng-core` v1.23.7 の `lib/ginseng/masking.rb`）。⚠⚠ **`SentryScrubber#initialize` はその `mask_url` をプローブに使い、読めなければ Sentry ごと立てない**（fail closed・`test/sentry_scrubber.rb` の `test_scrub_exception_message` が正テスト）。🔴 **「キー名でしか落とせない／いまは踏まない」と書いてあった段は 1.15.28 の話**で、**新しい安全機構の前提と正面から逆だった**（⚠ **版を書いた記述は、版を上げた日に探す**）
- ⚠ **テストの共通処理は `setup` メソッドではなくコールバック（`setup do ... end`）で登録する。** メソッドにすると、サブクラスが `setup` を定義して `super` を忘れた瞬間に外れる。**忘れても落ちない**ので素通しに気付けない（WebMock の通信遮断で実際に起きうる形だった）
- **秘密情報はログに出さない。** OAuth 認可コード・アクセストークン・API キーは scrub 対象に入れる
