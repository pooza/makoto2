# デプロイ・運用と実行環境

> 2026-12-15 に `docs/CLAUDE.md` から分けた（#767）。本文の「上記」「下記」は、元の `docs/CLAUDE.md` の並びを指すことがある（節の名前で引く）。

## デプロイ・運用

🔴 **実機に当てる手順の正本はスキル [`deploy`](../.claude/skills/deploy/SKILL.md)**（2026-11-05・#536。時刻の門・登録ログの確認は `scripts/` に入れた）。⚠ **この節は箱の構成と、`Restart=always` などの前提**を持つ。

- **デプロイは SSH 経由。ステージング → 本番の順**
- 🔴 **本番（`rubicon`）の再起動・デプロイは日曜 08:30〜09:00 を避ける**（→ 上記「日曜 08:30〜09:00 は『実況の時間』」）。⚠ **`bydo` は投稿先が別の箱なので対象外**
- 🔴 **`restart` を引くのは人だけではない**（2026-08-28 訂正・Codex の指摘 2 巡）。⚠⚠ **`makoto2.service` は `Restart=always` / `RestartSec=5`**（正本は chubo2 の `app/cookbooks/makoto2/templates/makoto2.service.erb`。こちら側の記述は [`makoto_daemon.rb`](../app/lib/makoto/daemon/makoto_daemon.rb) と [`heartbeat.rb`](../app/lib/makoto/heartbeat.rb) のコメント）。
    - 🔴 **`systemctl stop` 以外の終わり方はすべて 5 秒後に起こし直される** — ⚠⚠ **異常終了だけではない。**`always` は**正常終了もシグナルでの停止もタイムアウトも**含む
    - ⚠⚠ **その起動が使うのは、systemd が既に読み込んでいるユニット設定** — 🔴 **自動再起動はユニットファイルを読み直さない**（読み直すのは `daemon-reload`）。⚠ **drop-in のファイルを消しただけでは効かず、騙した時刻の環境変数はそのまま残る**
    - 🔴 **したがって #174（リハーサルの drop-in の撤収漏れ）は、人が `restart` を叩かなくても発火する** — ⚠⚠ **落ちて上がるだけで、騙した時刻の 162 投稿が始まる**
    - ⚠ **撤収の手順が「drop-in 削除 ＋ `daemon-reload` ＋ 再起動」なのはそのため**（→ 上記のリハーサル記録。⚠⚠ **`ls` で消えていても、`daemon-reload` を挟むまでは効いていない**）
- ⚠ **パッケージ由来の無人再起動は別の話で、そちらは入っていない**（2026-08-27 実測）。🔴 **`rubicon` / `bydo` には `unattended-upgrades` も `needrestart` も入っていない** — ⚠⚠ **LXC CT の Ubuntu テンプレートに含まれず、chubo のレシピも「パッケージを新規導入はしない」**（`apt-daily-upgrade.timer` は enabled だが、パッケージが無ければ何もしない）。⚠ **これは [`pooza/chubo2#204`](https://github.com/pooza/chubo2/issues/204) で見直しの対象**（ダイスキー本番が無人の一斉再起動で 53 分止まった件の積み残し）。🔴 **CT にも入れる判断になったら #174 の優先度はさらに上がる** — ⚠⚠ **いまの引き金は「常駐が `systemctl stop` 以外で終わったとき」だが、そのときは「更新のたび」が加わる**
  - 🔴 **2026-08-29 の実測で栓の場所が動いた**（[`pooza/chubo2#204`](https://github.com/pooza/chubo2/issues/204)）— ⚠⚠ **サービスを起こし直しているのは `unattended-upgrades` の `Package-Blacklist` ではなく `needrestart`。**⚠ **8/27 の redis 障害のとき、`redis-server` は既に blacklist に入っていたのに再起動されている**
  - ⚠ **`rubicon` / `bydo` はそもそも自動更新が走っていない**（`20auto-upgrades` が空）ので、いまの結論は変わらない。🔴 **ただし「blacklist に入れておけば安全」は成り立たない** — ⚠⚠ **CT にも入れる判断になったら、見るのは `needrestart` の設定のほう**
  - ✅ **[`pooza/chubo2#204`](https://github.com/pooza/chubo2/issues/204) は 2026-08-30 に方針を決めて閉じた**（2026-09-03 の同期で確認）。🔴 **「本番で無人のサービス自動再起動を許すが、地雷付きのサービスだけ `needrestart` の `override_rc` で外す」** — ⚠ **`$nrconf{restart} = 'l'` で全部止める案は採らない**（**security 更新を自動で当てている意味が半分になる**）。⚠⚠ **いま外してあるのは `vulcan`（`postgresql` / `redis-server` / `mulukhiya-`）と `kues`（`pm2-root` / `smbd` / `nmbd`）だけ。**
  - 🔴 **MAKOTO 側の条件は積み残しとして明記された** — ⚠⚠ **「日曜 08:30〜09:00 を外す」「11/1〜11/4 は無人再起動を止める」は `apt-daily-upgrade.timer` の `OnCalendar` 側の話**で、**#204 が置いた栓（`needrestart`）とは別の口。**⚠ **CT に無人更新を導入するときに判断する**、という形で向こうに残っている。🔴 **したがって「CT にも入れる判断になったら #174 の優先度が上がる」は生きている。**
  - 🔴 **2026-09-08 の同期で [`pooza/chubo2#227`](https://github.com/pooza/chubo2/issues/227) が起票されていた** — ⚠⚠ **「無人更新は入れるが再起動しない」という設定が、年単位で黙って育つ**（**writersBASE の `wiki` が 1 年 23 週間ぶん再起動待ちで、`linux-image` 5 世代が反映されていなかった**）。⚠ **気づく仕組み（`reboot_required`）は毎日報告していたが、「失敗ではない」ので Sentry に出口が無かった。**
    - ⚠ **`rubicon` / `bydo` は `unattended-upgrades` 自体が入っていない**（2026-08-27 実測・上記）ので、**いまの結論は変わらない。**
    - 🔴 **ただし #174 の見通しが 1 段はっきりした** — ⚠⚠ **CT に無人更新を入れても、`chubo-core` の既定は `Automatic-Reboot: false`** なので、**「更新のたびに落ちて上がる」にはならない。**⚠ **引き金として増えるのは「人が溜まった再起動をまとめて叩く日」のほう**（**#174 が踏まれるのは、その 1 回。**⚠⚠ **数は減るが、まとめて叩く日は本番が長く止まっている日でもある**）。
- リモートの `develop` が diverge したら、merge-only を確認したうえで `reset --hard` で origin に揃えてよい
- 稼働先の構成・SSH エイリアス・接続情報は [pooza/chubo2 `docs/infra-servers.md`](https://github.com/pooza/chubo2/blob/main/docs/infra-servers.md)、チューニングは [`docs/infra-tuning.md`](https://github.com/pooza/chubo2/blob/main/docs/infra-tuning.md) を正本とする（⚠ **2026-08-23 に [`infra-note.md`](https://github.com/pooza/chubo2/blob/main/docs/infra-note.md) が 8 ファイルへ分割され、あちらは索引になった**）

⚠ **このリポジトリは public。** ネットワーク構成（許可 CIDR・プレフィクス）、ホストの権限設定、バックアップの所在といった運用の詳細は**このリポジトリに書かず、chubo2（private）側に書く**。docs には「chubo2 を見よ」というポインタだけを置く。

### 実行環境: 開発は `bydo`、本番はもう 1 つの CT（2026-07-30 決定）

**開発と本番で CT を 2 つ持つ。どちらも Proxmox `pve` 上の LXC（Ubuntu 26.04・2 vCPU）。**⚠ **`bydo` のメモリは起票時の想定が 2GB だったが、実測は 1GB**（2026-08-05・`free -h`）。makoto2 の実使用は 42MB なので当面は困らないが、⚠ **台詞コーパスを増やすときに効いてくる**。

| 用途 | ホスト | 状態 |
| --- | --- | --- |
| 開発 | **`bydo`** | ✅ **2026-08-05 にレシピ適用・makoto2 が稼働中**（`pooza/chubo2#98`）。配置は `/home/deploy/repos/makoto2/`、systemd `makoto2.service`、Ruby 4.0.6（YJIT）、追うブランチは **`develop`** |
| 本番 | **`rubicon`** | ✅ **2026-08-15 にレシピ適用・makoto2 が稼働中**（`pooza/chubo2#104`）。⚠ **アドレスは起票時の予定から変わっている**（正本は chubo2 のインフラノート）。追うブランチは **`main`**（**いまは `v0.5.1` = `588b72e`・2026-09-13 デプロイ**。⚠⚠ **過去の版はここに並べない** — 正本は [リリース一覧](https://github.com/pooza/makoto2/releases)（→ 上記 ドキュメント表記規約））。⚠ **投稿先は `precure.ml` の `@makoto`** |

⚠ **投稿先のアカウントは箱とは別に要る。**✅ **ステージング（キュアスタ！の dev25）の `@makoto` は 2026-08-13 に作った**（`pooza/chubo2#160`）。⚠⚠ **表示名・bot フラグ・アイコン・プロフィールまで本番から複製してある** — **#13 / #14 は 8 時間 240 枠を目視で確認する作業なので、原稿の改行位置・文字数・連投の見え方が本番と一致していないと検証にならない**から。⚠ **`bydo` の `config/local.yaml` も `@test` から差し替え済み**。

アドレス・接続情報は [pooza/chubo2 `docs/infra-servers.md`](https://github.com/pooza/chubo2/blob/main/docs/infra-servers.md) を見る。

🔴 **2026-09-06 に `rubicon` へホスト firewall（`nftables`）が入った**（[`pooza/chubo2#215`](https://github.com/pooza/chubo2/issues/215)・**`oscura` / `bydo` に続く最後の 1 台**）。⚠ **`4567` が LAN の全ホストから読める状態が閉じた** — ⚠⚠ **出ていたのは `/healthz` 系 3 本だけ**（正常時は `OK` の 5 バイト・**投稿先もトークンも台本も曲データも 1 バイトも出ない**）ので、**実害ではなく「宣言としての一貫性」の話。**

✅ **2026-09-08 の同期で本番の健全を実機で確かめた** — **`9550d20`（v0.4.1）・`running`・`jobs 5`・`heartbeat` / `tick` とも生・`orphans` 無し・drop-in 無し**、`ActiveEnterTimestamp` は **2026-08-29 05:43 JST**（**firewall の適用で常駐は落ちていない**）。⚠ **`posting` は `never posted`** — 🔴 **本番は 11/1 まで 1 通も出さないので、これが正常**（**無音を異常の証拠にしない**）。

✅ **同じ日に v0.5.0 を入れた** — **`cdd3a7e`（v0.5.0）・`running`・`jobs 7`・`/healthz` の 3 口とも 200**（→ 下記「v0.5.0 をリリースし、本番へ入れた」）。🔴 **`morning` / `song` が名指しで登録され、本番が初めて日常の投稿を持った。**

⚠ **`rubicon` だけ postfix が `0.0.0.0:25` で `bydo` は `127.0.0.1:25`** という差が同時に見つかっている（[`pooza/chubo2#121`](https://github.com/pooza/chubo2/issues/121) のドリフトの実例）。⚠⚠ **makoto2 は postfix を使っていない**ので、こちらの作業の前提にはならない。

🔴 **11/1〜11/4 はインフラ作業が凍結される**（chubo2 側の取り決め）。⚠ **`rubicon` に手を入れる用事は 10 月中に出しておく。**

- **`bydo` は開発環境であって、ステージングでも本番でもない。** リリース手順の「ステージング検証」も当面はこの CT で兼ねる（開発環境と検証環境が同じであることを承知の上で運用する）
- ✅ **2026-08-05 に稼働開始。**手順は `pooza/chubo2` の cookbook（`app/cookbooks/makoto2/`）と `docs/infra-servers.md`「MAKOTO 開発環境 (bydo)」が正本。makoto2 側で覚えておくのは次の 4 点:
  - **`bin/chubo --nodes=bydo --recipes=ruby,makoto2`** で構築する（chubo2 側で実行）
  - ⚠⚠ **`config/local.yaml` と `var/corpus/*.json` はレシピが作らない。**前者は秘密情報、後者は第三者の著作物でどちらもリポジトリに無いため、**運用者が scp で置く**。⚠ 曲データ（[seed/](../seed/)）は git 管理下なのでレシピの `track import` だけで入る
    - 🔴 **2026-10-20 から、`var/corpus/{quote,message}.json` は元のダンプ（`makoto_2026-02-13.sql`）とは中身が違う** — **一人称の「わたし」を「私」に置き換えた**（→ [makoto-persona-relations.md](makoto-persona-relations.md)「一人称の表記は『決めごと』」）。⚠⚠ **`tools/pgdump_to_json.py` で SQL から作り直すと「わたし」に戻る**ので、**作り直したら置き換え直す**。⚠ **置き換える前の JSON は、手元・`bydo`・`rubicon` の `var/corpus_backup_20261020/` に残してある**
  - 🔴 **レシピは `enable` するだけで `start` しない。**投稿するボットなので、レシピの副作用として投稿が始まる形にしない。起動は `systemctl start makoto2`
  - ⚠ **ログは `/var/log/makoto2.log` と `journalctl -t makoto2` の両方**に出る（ident は `makoto2`）
- **本番を自宅に置く判断の根拠**（`pooza/chubo2#103`）— クラウド（Linode）を検討したが、選ぶ主たる根拠だった電源事情が実測で消えた。**残るリスクは電源ではなく作業起因で、これは置き場を変えても消えない**
- ⚠ **ライブ期間（11/1〜11/4）はインフラ作業を凍結する。** 過去の実障害はいずれも作業起因なので、これが一番効く歯止め。**MAKOTO の箱だけでなく、同じ物理ホストに載っているものへの作業も止める**（LAN の名前解決が止まれば MAKOTO も止まる）。更新したいものは 10 月中に済ませる
- **inbound は原則として開けない。** 管理コンソールを作らない決定の帰結として、通信は基本 outbound だけ（Mastodon API / Anthropic API / cure-api）。証明書も逆プロキシの vhost も要らない
  - ⚠ **例外は死活監視の口だけ**（`/healthz`・#84 → 上記「監視の口は HTTP で外から叩く」）。⚠⚠ **LAN 限定・読み取り専用で、既定は `127.0.0.1`。****管理コンソールを作らないという決定は変えていない**
- **置き場に依存しないデプロイにしておく** — SQLite ＋ 常駐 1 本 ＋ inbound 無しという構成は可搬性が高い。レシピを特定のホストに寄せなければ、**この判断は後から低コストで覆せる**（実際に自宅が不適だと分かったときの退路）
- ✅ **`rubicon` は 2026-08-15 に構築した**（`pooza/chubo2#104`）。`bydo` と同じ手順で、違うのは次の 3 点だけ:
  - ⚠⚠ **`config/local.yaml` の `environment` が `production`、`url` が `https://precure.ml`、`acct` が `makoto`。**⚠ **ここを間違えると本番の箱がステージングへ 162 枠を投げる**
  - ⚠ **本番用のアクセストークンを別に発行した**（gomander の Doorkeeper・アプリ名 `mulukhiya-makoto`・`app_id=5998`）。**スコープは発行後に変更できない**ので `read:accounts read:notifications write:statuses write:media` を最初に入れてある
  - ⚠ **`--recipes=ruby,makoto2` の `ruby` を省かない。**`rubicon` には rbenv が無い状態から始めた
- ✅ **死活監視も繋がった**（Uptime Kuma・`pooza/chubo2#98` クローズ・2026-08-16）。⚠⚠ **これが #15 の完了条件だった。**⚠ **前提だった #78 / #79 は v0.2.1、監視の口（#84）は v0.2.2 で本番に入った**
  - ⚠⚠ **monit ではなく Kuma に載せる**（→ 上記「監視の口は HTTP で外から叩く」）。**monit は fleet 全体で退役方向**で、⚠ **Kuma のモニタは 99 本すべてが `http`**
  - ⚠ **`/healthz` / `/healthz/posting` / `/healthz/orphans` の 3 本を登録する。**⚠⚠ **後ろの 2 本に自動復旧を紐付けないこと** — **孤児も投稿の失敗も、常駐を入れ直しても直らない**（→ 上記「死活監視」）
  - ✅ **モニタは 3 本とも UP**（`makoto2 (rubicon)` 60s / `posting` 300s / `orphans` 300s。通知は他 25 本と同じ SendGrid ＋ Matrix）
  - ⚠⚠ **`config/local.yaml` に `monitor.bind: 0.0.0.0` を書くまで LAN からは届かない。**⚠ **既定を `127.0.0.1` にしたのは「開いていない」を既定に残すため**なので、これは箱ごとの明示的な一手。⚠⚠ **`config/local.yaml` はレシピが作らないので、箱を建て直すと消える**（chubo2 の `infra-servers.md`「MAKOTO 開発環境 (bydo)」に足してある）
  - ⚠ **`maxretries` はフリートの `0` ではなく `1` にした。**⚠⚠ **再起動の一瞬に意図的に 503 を返す**設計なので、1 回の失敗で赤にすると更新のたびに鳴る。**検知は最悪 120 秒遅れる**
  - 🔴 **検知が効くことまで確かめた**（2026-08-16）— ⚠ **本番には触らず `bydo` に使い捨てモニタを立てて実施**（通知も外した）。`stop` → **20 秒で `connect ECONNREFUSED` の DOWN** → `start` → 20 秒で UP。⚠⚠ **口を別プロセスにしなかったことがここで効いている**（TCP の接続失敗がそのまま「死んでいる」の検知になる）

### 引き継いだ既知ドリフト → ✅ 解消済み（2026-07-31）

nginx の `/makoto` ロケーションが Mastodon フォークの vhost に残っており、**キュアスタ！のサーバー移行（gomander）にもそのまま引き継がれていた**。**これは旧実装の管理コンソールで、makoto2 では踏襲しない。**✅ **キュアスタ！・デルムリン丼の 2 台とも削除済み**（`pooza/chubo2#99` クローズ・502 → 404 を確認）。詳細は [makoto-legacy.md](makoto-legacy.md)。
