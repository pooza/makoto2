# makoto2

Mastodon サーバー「[キュアスタ！](https://precure.ml)」で稼働する AI マスコットボット **MAKOTO**（[@makoto](https://precure.ml/@makoto)）の作り直し。

旧実装 [pooza/makoto](https://github.com/pooza/makoto)（アーカイブ済み）のコードは引き継がず、機能を 4 つ（曲紹介 / 朝挨拶 / チャットボット / 11 月 4 日のバースデーライブ）に絞って作り直す。

✅ **本番で稼働中。**11 月 4 日のバースデーライブと、日常運用の 3 機能（曲紹介・朝挨拶・チャットボット）。チャットボットは `1.0` から — フォロワーからのメンションに、LLM（Claude）で真琴として返事をする（⚠ API キー `/anthropic/api_key` が無ければ返事をしない・受信は続く）。`1.1` から、曲とプリキュアを調べて答え（makoto2 の曲データと cure-api）、その日の自分の投稿（朝挨拶・曲紹介）を覚えて話す。`1.2` から、最近のプリキュアのニュース（増子の「サンクルミエール通信」）を知っていて、訊かれたら記事を読んで答える。`1.3` から、ニュースの見出しを数日ぶん知っていて話が続けば記事を読みに行き、他の作品のプリキュアも cure-api で引いて（好きなものも）話す。`1.4` から、プリキュアと声優の誕生日に朝 9 時からお祝いを投稿する（旧 MAKOTO の仕事の復帰）。

⚠ 版は [リリース一覧](https://github.com/pooza/makoto2/releases) を見る（ここに版を書かない）。⚠⚠ **タグは本番へ入れる前に打つ**ので、最新のリリースが本番で動いているとは限らない — **本番に入った版は [docs/archive/releases-1.md](docs/archive/releases-1.md) のデプロイの記録が正本。**

2026-07-30 に起動した。節目の日付は [docs/CLAUDE.md の「沿革」](docs/CLAUDE.md#沿革) にまとめてある。

- [docs/CLAUDE.md](docs/CLAUDE.md) — 開発ガイド（プロジェクトのルール・運用手順の正本）
- [docs/makoto-persona.md](docs/makoto-persona.md) — 剣崎真琴の人物設定と、MAKOTO が語ってよい範囲
- [docs/makoto-legacy.md](docs/makoto-legacy.md) — 旧実装の経緯と引き継ぐ資産（台詞コーパス）
- [docs/birthday-live.md](docs/birthday-live.md) — 11 月 4 日バースデーライブの要件
- [docs/track-corpus.md](docs/track-corpus.md) — 曲データの自動収集

## 動かす

Ruby は [.ruby-version](.ruby-version) のバージョンを使う。

```sh
bundle install
cp config/local_sample.yaml config/local.yaml  # 秘密情報はここに書く（コミットしない）
bundle exec rake migration:run
```

常駐プロセスは 1 本だけで、投稿のスケジュールはその中で回す。

```sh
bin/makoto_daemon.rb start|stop|restart|status
```

運用操作は CLI のサブコマンドで行う（管理コンソールは作らない）。

```sh
bin/makoto tree  # サブコマンドの一覧（下は抜粋）

bin/makoto version  # バージョンと実行環境
bin/makoto config  # 設定（秘密情報はマスクされる）
bin/makoto whoami  # Mastodon のアカウントを表示（投稿はしない）
bin/makoto post TEXT  # 投稿する

bin/makoto corpus import  # 台詞コーパスを投入する（何度実行してもよい）
bin/makoto corpus stat  # 投入済みコーパスの件数
bin/makoto track import  # 曲データを投入する（何度実行してもよい）
bin/makoto track stat  # 曲データの件数（kind ごと・抽選の母集合）
bin/makoto message import PATH --prune  # 原稿・台本をファイルから取り込む

bin/makoto morning preview --days=7  # 朝挨拶を数日ぶん下見する（投稿しない）
bin/makoto morning slot  # 朝挨拶の枠・原稿の本数・一周の長さ
bin/makoto song preview  # 曲紹介を数日ぶん下見する（投稿しない）
bin/makoto song sample  # kind ごとに本文を組んで表示する（投稿しない）
bin/makoto song slot  # 曲紹介の枠・前置きの本数・抽選の母集合
bin/makoto live setlist --date=2026-11-04 --mc  # ライブの並びを下見する（投稿しない）

bin/makoto chat try TEXT  # 返事を作らせて表示する（投稿しない・課金あり）
bin/makoto chat penalties  # 悪戯の印が付いた相手と、ペナルティの期限
bin/makoto chat forgive ACCT  # ペナルティと印を消す（判定の間違いを直す）
bin/makoto chat block ACCT  # 返事をしない相手に載せる（unblock で外す・blocks で一覧）
bin/makoto chat follow-sync  # 返す・外すフォローを表示する（--apply で外す数の歯止めを外して 1 回だけ通す・#614）
bin/makoto outreach preview  # 自分から話しかける候補の下見（投稿しない・課金なし）
bin/makoto outreach off ACCT  # こちらから話しかけない相手に載せる（on で外す・list で一覧）
bin/makoto chat ledger  # チャットボットに渡す台帳を表示する
```

死活監視はここを叩く。⚠⚠ **終了コードで返す。**

```sh
bin/makoto status  # 0 健全 / 1 異常（復旧させる）/ 2 警告（人が見る）
```

⚠ **`2` で復旧を叩かせないこと。**孤児プロセスは再起動の瞬間に一時的に 2 本になりうるので、**検知 → 再起動 → 検知のループ**になる。⚠⚠ **投稿の失敗（`posting`）も `2`** — **トークンの失効も設定の欠落も、常駐を入れ直しても直らない。**

⚠ **`jobs` は「登録された本数」で「出た本数」ではない。**投稿が実際に出ているかは `posting` の行を見る。⚠⚠ **原稿が無い日は投稿しないのが正常**なので、`never posted` は異常ではない。

箱の外（Uptime Kuma など）からは HTTP で叩く。⚠ **常駐の中で開くので、常駐が落ちれば口も閉じる。**

```sh
curl http://127.0.0.1:4567/healthz  # 生死・ハートビート・登録本数（＝ 1）
curl http://127.0.0.1:4567/healthz/posting  # 投稿が続けて落ちていないか（＝ 2）
curl http://127.0.0.1:4567/healthz/orphans  # 孤児プロセス（＝ 2）
```

⚠⚠ **既定は `127.0.0.1` なので、外から叩くには `config/local.yaml` に `monitor.bind` を書く。**⚠ **LAN 限定・読み取り専用の死活の口**であって、管理コンソールではない。

⚠ **`/healthz/posting` と `/healthz/orphans` に自動復旧を紐付けないこと**（`makoto status` の `2` と同じ理由）。

## 開発

```sh
bundle exec rubocop  # lint
bundle exec rake test  # テスト
bundle exec rake config:lint  # 設定のスキーマ検証
```

ログは syslog に出る（`journalctl -t makoto2`）。

## ライセンス

MIT License（[LICENSE](LICENSE)）
