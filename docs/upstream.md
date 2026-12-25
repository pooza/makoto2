# 上流（ginseng-*）への追随: 当番と各回の記録

> 2026-12-15 に `docs/CLAUDE.md` から分けた（#767）。本文の「上記」「下記」は、元の `docs/CLAUDE.md` の並びを指すことがある（節の名前で引く）。

## 🔴 json 3 が安全なのは yajl の上書きに依存しているから（2026-09-26・#426）

⚠⚠ **`Gemfile.lock` の json は 3.x で、json 3 は未知のキーワードを `ArgumentError` にする。**⚠ **HTTParty の `parser.rb` は `JSON.parse(body, quirks_mode: true, allow_nan: true)`、`ActiveSupport::JSON.decode` は位置引数の Hash を渡す**ので、**素の json 3 ではどちらも落ちる**（実測: `unknown keyword: quirks_mode` / `wrong number of arguments (given 2, expected 1)`）。

🔴 **アプリで通っているのは、`ginseng-core` の `ginseng.rb` が `require 'yajl/json_gem'` して `JSON.parse` / `generate` を差し替えているから**（`JSON.method(:parse).source_location` が yajl を指す）。⚠ **重複キーを拒む json 3 の挙動も yajl が消している。**

⚠⚠ **`ginseng-core` が yajl を外した日には、Mastodon・cure-api・iTunes の `parsed_response` が全部 `ArgumentError`** — **投稿の口では「投稿は出たのに unexpected shape で失敗」の形になる。**✅ **`test/http.rb` の `test_json_is_parsed_through_the_yajl_override` がその日に赤くなる。**⚠ **上流の追随（手順 8.）で `ginseng.rb` の `require` が動いていたら、まずここを見る。**

## 🔴 上流に追随する当番が無い（2026-08-18・#101）

⚠⚠ **`Gemfile` は `branch: 'main'` で固定していないのに、`Gemfile.lock` が 2026-08-01 前後で止まっている** — **`ginseng-core` は `1.15.28` / `4b134ce`、`ginseng-fediverse` は `1.8.25` / `60a38da` のまま。**🔴 **差は開き続けている** — ⚠ **2026-08-18 時点で 33 commits 先だった `ginseng-core` は、2026-08-23 時点で 86 commits 先**（`4a029e9`。`1.15.29` 〜 `1.16.x` 〜 `1.18.x` を跨ぐ）。⚠ **`ginseng-fediverse` は 8 → 17 commits 先**（`0129fa5`）。

🔴 **その結果、上流で既に直っている穴を 2 回自分で直し直した** — **#97**（`logger.warn` が scrub / マスクを通らない ＝ `pooza/ginseng-core#499`・**1.15.35 で修正済**）と **#35**（`format: uri` ＝ `pooza/ginseng-core#516`・**1.18.0 で修正済**）。

⚠ **「先に自分の箱を塞ぐ」（→ #37）の判断そのものは正しい。**⚠⚠ **抜けているのは、塞いだあとに上流へ追随する当番のほう。**

⚠⚠ **取り込めていないもので効くのは `pooza/ginseng-core#509` / `#510`** — **`Ginseng::Daemon#alive?` が `EPERM` を「死んでいる」と読み**、**`run_stop` が `remove_pid` のあとで `TERM` を送って `EPERM` を拾わない**（＝ **pid ファイルだけ消えて孤児が確定する**）。⚠ **「プロセスの寿命を設計に含める」に真正面から当たる**うえ、⚠⚠ **#80 の黄 6 で `alive?` を上書きしたが、`super` の先はまだ fail-open。**

⚠ **取り込みは無条件に安全ではない**（`HTTP#repeat` の再送対象・`Config#reload`・`format: uri` の厳格化が同梱される）。⚠⚠ **リハーサル（10 月）より前に、`rubicon` の `config/local.yaml` へ `rake config:lint` を当ててから入れる。**⚠ **ライブ直前の `bundle update` は避ける。**

### ✅ 当番の空白は埋まった（2026-08-20・オーナーから）

🔴 **`ginseng-*` に専任のプロジェクトができた。**⚠⚠ **Issue か PR を出せば向こうで管理される**（🔴 **なるべく PR** → 下記「`ginseng-*` との往復」）。**makoto2 が上流のコードを抱え込む必要は無くなった。**

⚠ **したがって、これ以降の分担はこう:**

| 出てきたもの | どこへ |
| --- | --- |
| ⚠⚠ **`Ginseng::*` の挙動そのもの** | 🔴 **`pooza/ginseng-core` などへ PR**（出せなければ Issue）。⚠⚠ **マージはしない**（2026-09-04・オーナー・**専任のエージェントがある**）— **こちらは催促までで止める** |
| ⚠⚠ **RuboCop 設定・Ruby の書き方の規約** | 🔴 **`pooza/ginseng-style` へ PR か Issue**（正本は向こう → 下記「lint の設定」） |
| **makoto2 の使い方・設定・当日の運用** | ここ |
| **11/4 に間に合わせるための暫定の塞ぎ** | ⚠ **ここ**（→ #111 の「先に自分の箱で塞ぐ」）。⚠⚠ **上流にも出したうえで** |

⚠ **「先に自分の箱を塞ぐ」はやめない。**⚠⚠ **変わったのは「塞いだきり誰も上流へ持って行かない」が無くなったこと**で、**11/4 という締め切りを持つ側が上流の反映を待てない事情は変わらない。**

✅ **実例**（2026-08-20）: **#100（429 で `Retry-After` を見ない）を `pooza/ginseng-core#525` として上流へ出した。**⚠ **#95（`return` の多行チェイン）は上流に既に判断があった**ので**makoto2 側はクローズ**（→ 下記「lint の設定」）。

### ✅ 追随した（2026-12-25・#827）— core 7.4.2 → 7.5.1

| 変わったこと | makoto2 に当たるか |
| --- | --- |
| core 7.5.1（security）: 設定や、設定を抱えたオブジェクトをログに渡すと、資格情報が平文で出ていた → 型の名前だけを出す | 渡す行は無い（`app` / `bin` / `lib` の `logger` の呼び出しを見直した・2026-12-25）。`test/logger.rb` に見張りを足した |
| core 7.5.1: `config.to_json` が型の名前を返す | 使っていない。`makoto config` は `secure_dump` の Hash を `to_yaml` で出すので変わらない |
| core 7.5.1: `/` で始まり、最後の部分が伏せる名前のキー（`/oauth/token` など）は項目ごと落ちる | この形のキーでログを出す行は無い |
| core 7.5.0（security）: URL をキーにした Hash の、キーの中の資格情報を伏せる | URL をキーにする行は無い |
| core 7.5.0: `NaN`・循環した Hash などを渡しても、例外を呼び出し側へ上げない | `SentryScrubber` も同じ `mask` を通るので、伏せ字で落ちてイベントごと捨てる形が減る |

- ⚠ **まだ伏せないもの**（上流 `pooza/ginseng-core#808`）: `config.to_h`・`config.inspect`・`Set`・`Struct`・任意のオブジェクトの中身。文字列にするか、要る項目だけを Hash にして渡す
- ✅ `bundle update --conservative` で動いたのは `ginseng-core` だけ
- ✅ 下見（`live setlist --date=2027-11-04 --mc --body --limit=160`・`morning preview --date=2027-01-05`・`birthday preview --date=2027-11-04`）と `makoto config` が前後で一致。伏せ字を 11 種の行で比べ、変わったのは上の表の 5 種だけ
- ✅ 1532 tests / 0 failures・rubocop 0・`config:lint` OK・bundler-audit 0

### ✅ 追随した（2026-12-21・#793）— core 7.2.2 → 7.4.2・fediverse 10.0.2 → 10.0.5

| 変わったこと | makoto2 に当たるか |
| --- | --- |
| core 7.4.2（security）: `Logger` に URI をオブジェクトのまま渡すと、資格情報が伏せられずに出ていた | `app` と `bin` の `logger` の呼び出しを検索した範囲で、URI のオブジェクトを渡す行は無い |
| core 7.4.1: `process_pattern` を宣言した常駐の `ps` を 5 秒で打ち切る | 宣言していない（#605）ので `ps` を呼ばない |
| core 7.4.1: `Ginseng::Daemon` を読むだけでは `open3` が入らない | `Open3` を使う `package.rb` は自分で `require` している |
| core 7.4.0: `mkcol` でも `host_validator` が効く | `mkcol` を使っていない |
| core 7.3.2・7.3.3: ホストの無い URL・送れないスキームを、送る前に `GatewayError` にする | 記事（`ChatArticle`）と見出し（`ChatNews`）は 最初の URL は `host_validator` の拒否が先に効くので、`rejection` での分類は変わらない。⚠ **リダイレクト先にホストが無い形（`http:///x` など）は、拒否ではなく `Unsupported redirect` になり、Sentry へ送らずログだけに残る**（どちらの版でも接続はしない・v1.5.1 のリリース前レビュー） |
| core 7.3.1: `start` だけを上書きした常駐が TERM で終わらない不具合を直した | `MakotoDaemon` は `stop` も上書きして `super` を呼ばないので、変わらない |
| core 7.3.0: `CommandLine#exec(max_bytes:)` | `CommandLine` を使っていない |
| fediverse 10.0.3〜10.0.5: 無毒化（`escape_sigils`）の速さと境界 | 使うのは `MastodonService.escape_sigils`（`TrackPresenter`）。変わるのは `#2・5次元` のような形と、長すぎるタグ名だけ |

- ✅ `bundle update --conservative` で動いたのは 2 つの gem だけ
- ✅ 下見の全文（`live setlist --date=2027-11-04 --mc --body --limit=160`・`morning preview --date=2026-12-22`）が前後で一致。曲と原稿の全件に `escape_sigils` を当てた結果も前後で一致
- ✅ 1523 tests / 0 failures・rubocop 0・`config:lint` OK・bundler-audit 0

### ✅ 追随した（2026-12-07・#736）— core 7.1.1 → 7.2.0・fediverse 10.0.0 → 10.0.1・style 1.1.15 → 1.1.16

🔴 **きっかけは addressable の Dependabot アラート 14 件**（2026-12-02〜03 公開・medium 6 / low 8・すべて 2.10.0 で直る）。⚠ bundler-audit の DB には同期の時点で載っておらず 0 件と出た。core 7.2.0 が addressable の床を 2.10.0 に上げたので、dependabot の #735（addressable だけ）ではなく追随で塞いだ。

| 変わったこと | makoto2 に当たるか |
| --- | --- |
| core: addressable の床 `>=2.10.0`（読めない URL を parse の段階で弾く） | `Ginseng::URI.parse` は `time_travel.rb` の 1 か所（設定の `/mastodon/url`）だけ。ほかは標準の `URI.parse` |
| core: httparty の床 `>=0.25.1`（相対 `Location` の解決・別オリジンへ Cookie を送らない） | `HTTParty` を直に呼んでいない。リダイレクトは core が自前で追う（上流 #655） |
| fediverse: 全角 `＃` だけの末尾行をフッタとして扱う・`TagContainer#add('＃foo')` の格納値が `'foo'` に | `TagContainer` に渡すタグは設定の半角だけ。投稿の本文に全角 `＃` の行は出さない |
| style: rubocop 1.92 → 1.93（cop の顔ぶれは同じ） | offense 0 |

- ✅ `bundle update --conservative` で動いたのは 3 つの gem と addressable 2.10.0・httparty 0.25.1・rubocop 1.93.0・rubocop-ast 1.54.0 だけ
- ✅ 下見の全文（`live setlist --date=2027-11-04 --mc --body --limit=160` の 740 行・`morning preview --date=2026-12-08` の 36 行）が前後で一致。1471 tests / 0 failures・rubocop 0・`config:lint` OK

### ✅ 追随した（2026-11-15・#670）— core 7.0.0 → 7.0.1・fediverse 8.0.0 → 9.0.0

| 変わったこと | makoto2 に当たるか |
| --- | --- |
| core 7.0.1（🔴 security）: マスクを `Logger#add` の 1 か所で通す（`unknown` / `add` の直呼びが平文で出ていた・上流 `#759` / `#761`）・`error` のバックトレースの行の URL もマスク（`#762`） | makoto2 は `unknown` / `add` を直に呼んでいない（grep）。`Makoto::Logger` は `Package` を足すだけで、水準のメソッドも `create_entry` も上書きしていない（上流の言う「二重に JSON になる」形は無い） |
| fediverse 9.0.0（⚠ 破壊的）: `PleromaService#streaming_uri` にトークンが載らない・`streaming_protocols` を足した | 当たらない。Mastodon だけで、`streaming_uri` は `MastodonService` の自前（トークンはヘッダ） |

- 🔴 **テストが 1 件落ちた**（`test_every_severity_goes_through_the_exit`・`info` で `SECRET` が平文）。⚠⚠ **上流の漏れではなく、テストの観測の位置のずれ** — テストは `add` を差し替えて出力を拾っていたが、7.0.1 からマスクは `add` の中で通るので、差し替えでマスクごと飛ばしていた。観測を `Syslog::Logger.syslog`（syslog に渡る文字列）へ移したら通った（アサーション 3410 → 3419）
- ✅ `bundle update --conservative` で動いたのは core と fediverse だけ
- ✅ 下見の全文（`live setlist --date=2027-11-04 --mc --body --limit=160` の 740 行・`morning preview`）が前後で一致。1392 tests / 0 failures・rubocop 0・`config:lint` OK

### ✅ 追随した（2026-11-07・#525）— core 5.0.0 → 5.1.0

上流 [`ginseng-core#739`](https://github.com/pooza/ginseng-core/issues/739) が v5.1.0 で閉じたので取り込んだ（minor・破壊的変更なし）。

| 変わったこと | makoto2 に当たるか |
| --- | --- |
| `JSON::Validator.use_multi_json = false`・gemspec から `multi_json` を外した | ✅ **#525 の警告が消える**（`rake config:lint` の `[DEPRECATION NOTICE]` が 5.0.0 で 1 行 → 5.1.0 で 0 行）。⚠ 文字列で渡すとパースが yajl になるが、`Config#errors` も `test/config.rb` も schema（`YAML.load_file` の Hash）・data とも Hash で渡している。schema に `.inf` / `.nan` は無い |
| `MASK_FIELDS` に `access-token` / `api_token` / `private_token` などを足した（ログで伏せる名前が増える） | 伏せる側へ広がるだけ。makoto2 はこれらの名前を出していない |

- ✅ `bundle update --conservative ginseng-core` で動いたのは core と `multi_json` の削除だけ
- ✅ 下見の全文（`live setlist --date=2027-11-04 --mc --body --limit=160` の 740 行・`morning preview`）が前後で一致。1164 tests / 0 failures・rubocop 0・`config:lint` OK

### ✅ 追随した（2026-11-05・#486 / #539）— core 1.25.1 → 5.0.0・fediverse 3.1.4 → 7.1.0

🔴 **手順の正本はスキル [`upstream`](../.claude/skills/upstream/SKILL.md)**（この回で作った・#539）。ここには記録だけ置く。

| 読んだ major | makoto2 に当たるか |
| --- | --- |
| core 2.0.0（`host_validator` が `follow_redirects` を尊重・`save_config` が symlink を拒む） | `account` は `follow_redirects: true` を明示済み（#486 の本文の追随）。`tmp` / `tmp/cache` は `bydo` / `rubicon` とも実ディレクトリ |
| core 3.0.0 / 4.0.0 / 5.0.0（資格情報と数える名前が増え、ガード付きの口で 3xx が `GatewayError` に・`secrets=` の型） | makoto2 はそれらのヘッダ・クエリを送らない。`CommandLine#secrets=` を使っていない |
| fediverse 4.0.0〜7.0.0（ガードの core への移動・`TootURI` / `NoteURI` / `upload_remote_resource` のホスト検証・`MulukhiyaService` のガード） | どの口も使っていない |

- 🔴 **テストが 6 件落ちた** — すべて `run_stop` の `kill` の記録。⚠ core 2.2.0（上流 `#673`）から `run_stop` が送る前に `alive_state_of` へ訊くので、**シグナル 0（在否の確かめ）が 2 本混ざった**だけで、TERM の宛先と本数は変わらない。⚠⚠ 落ちていた間は、後ろの「pid ファイルを残す / 消す」の確かめが走っていなかった（直したらアサーションが 5 本増えて全部通った）
- ⚠ `bundle update` を `--conservative` なしで回すと `facets` 3 → 4 などが混ざった → 付けて回し直した（増えたのは `resolv` 0.8.1 だけ）
- ✅ 下見の全文（`live setlist --mc --body --limit=160` の 740 行・`morning preview`）が前後で 1 バイトも変わらない。1147 tests / 0 failures・rubocop 0・`config:lint` OK
- ⚠ **#525（json-schema の MultiJSON 警告）はこの版では片付かない** — 上流 `ginseng-core#739` が open のまま

### ✅ 追随した（2026-09-06・#257）— 常駐の pid まわり

🔴 **`ginseng-core` 1.23.5 → 1.23.7**（`d53a18b` → `b6e736d`・**5 commits**）。⚠⚠ **同梱は無い**（**依存の版も 1 つも動いていない**）。

| 上流 | 中身 |
| --- | --- |
| [`#622`](https://github.com/pooza/ginseng-core/issues/622) | 🔴 **`start` 同士のレースで 2 本立つ** — ⚠⚠ **pid ファイルが書かれるのは `bundle exec` のブートの数秒後**なので、**その窓に入った 2 本目も「未起動」と判断してすり抜けていた**。✅ **`write_pid` を `O_EXCL` ＋ `flock` で原子的にした** |
| [`#627`](https://github.com/pooza/ginseng-core/issues/627) | 🔴 **空・壊れた pid ファイルで `0` を返していた** → ✅ **`parse_pid` が `nil` に倒す** |
| [`#629`](https://github.com/pooza/ginseng-core/issues/629) | pid ファイルの **symlink を辿っていた**（`File::NOFOLLOW`・読む量と桁数も切る） |
| [`#633`](https://github.com/pooza/ginseng-core/issues/633) / [`#635`](https://github.com/pooza/ginseng-core/issues/635) | **起動しなかったことがどこにも残らなかった**（`run_restart` が子の stderr を `/dev/null` へ付け替えるため） |

⚠⚠ **`0.5` の箱に入れた理由は 11/4 のほう** — 🔴 **8 時間・160 枠を 1 本のプロセスが回す**ので、**2 本立てば全枠が二重投稿。**⚠ **`makoto2.service` は `Restart=always`** なので、**人が `restart` を叩かなくても起動の経路は踏む。**

**⚠ 引くだけでは済まなかった（2 件）:**

🔴 **1. `alive_state` が「読めない」を `:dead` に化けさせていた。**⚠⚠ **上流の `pid` は「無い」も「読めない」も `nil` に畳む**ようになったが、**こちらの override は `super` のあとに `pid` を読み直す** — ⚠ **`daemon_pid?` の `pid&.positive?` が `nil` を `false` ＝「常駐ではない」に倒す。**

⚠⚠ **上流がこの形を名指しで警告している**（`Daemon::PidFile#pid_file_unreadable?` のコメント）。🔴 **`run_start` は上流が `abort_if_running!` で先に拒むので届かない** — ⚠ **こちらで塞ぐのは `restart` と `status` の経路**（**`run_restart` は `run_stop unless alive_state == :dead`** なので、**生きている常駐を止めずに 2 本目を立てる**）。✅ **番号が取れなければ `:unknown` を返すようにした。**

⚠⚠ **ただし `nil` を全部 `:unknown` に倒すと、今度は `restart` が止まる**（Codex の P2）。🔴 **`super` が見たあとに常駐が終了して pid ファイルを消した**なら、**それは「読めない」ではなく「もう居ない」** — ⚠ **`:unknown` と答えると `run_restart` が `run_stop` へ入り、番号が無いので `abort_stop!` で落ちて後継を起動しないまま終わる。**✅ **上流の `alive_state` と同じく `pid_file_unreadable?` で分けた**（🔴 **`ENOENT` では立たない**）。

🔴 **2. `run_stop` が壊れた pid ファイルを消さなくなった。**⚠⚠ **`1.23.5` までは `pid` が `0` になり、こちらの `stoppable?` が止めて pid ファイルを消していた** — ⚠ **いまは上流が `abort_stop!` で先に止め、pid ファイルは残す。**🔴 **残っても詰まらない**（**次の `run_start` の `write_pid` が「pid として読めない中身」を原子的に奪う** — `#622`）。⚠ **テストの期待をそちらへ寄せ、「奪えること」を 1 本足した。**

⚠⚠ **どちらも「回避策を上流へ返した先で挙動が変わった」形**（→ #198 / #199 と同じ）。🔴 **`pid&.positive?` の 1 枚は残した** — **上流の保証に寄りかかる守りを 1 枚だけにしない。**

⚠ **#200（`alive_state` が pid を 2 回読む）はこの版では畳めていない。**🔴 **`super` は番号を返さない**ので、⚠⚠ **上流を写し取らずに 1 回読みへ寄せる形が無い**（**写すと上流が動いた日に黙って古くなる** — 実際この版で `alive_state` は組み替わった）。⚠ **上流は `abort_if_running!` / `run_status` の側で「検査のあいだに変わったか」を見て閉じた**ので、**残っているのは `run_restart` の経路だけ。**

### ✅ 追随した（2026-08-24・#101）

⚠ **実機（`bydo`）で当てた結果は #101 / #137 / #138 / #187 のコメント**（タスクの正本は Issue）。**ここには方法だけ置く。**

🔴 **`ginseng-core` 1.15.28 → 1.19.0**（`4b134ce` → `264c5a5`）、**`ginseng-fediverse` 1.8.25 → 1.8.30**（`60a38da` → `121c880`）。⚠ **`0.4` の頭で当てる**という 2026-08-19 の判断どおり、**v0.3.0 を本番へ入れた翌日。**

**自分の箱に積んでいた 4 つを上流へ返した:**

| 畳んだもの | 上流 | ⚠ 上流のほうが良い点 |
| --- | --- | --- |
| **`Logger#scrub`**（不正なバイト列・#79） | `#518` | 🔴 **`force_encoding` ではなく `encode`** — ⚠⚠ **Shift_JIS が壊れない** |
| **`Logger` の `warn` / `debug` / `fatal` の上書き**（#97） | `#499` | ⚠ **ブロック形式を殺さない**（こちらは `ArgumentError` にしていた） |
| **`Logger#drop_secrets`**（#82） | `#529` | 🔴 **fail closed**（`_mask_error` を出して中身を出さない） |
| **`Makoto::HTTP` の 5 メソッドの上書き**（#137 / #90） | `#514` | ⚠ **`http.timeout = 10` でインスタンス単位も効く** |
| **`MakotoDaemon#process_present?` / `run_stop`**（#111） | `#509` / `#510` / `#532` | 🔴 **`:unknown` という 3 つ目の答え**＋⚠⚠ **後継の pid ファイルを消さない手当て** |
| **`HashtagSource` の `force_encoding.scrub`**（#171） | `ginseng-fediverse#248` | ⚠ **入口で `encode`** — **化けた文字列で重複判定をしない** |

⚠ **`Retry-After`（#100）も上流 `#525` で入った**ので、**こちらは追随しただけ**（⚠⚠ **長すぎる待ちは待たずに諦める**上限つき）。

🔴 **ただし Mastodon 本体は 429 に `Retry-After` を返さない**（2026-09-26・#425）— ⚠⚠ **付けるのは `X-RateLimit-Reset`（ISO 8601）だけ**（`config/initializers/rack_attack.rb` の `throttled_responder` と `Api::RateLimitHeaders`）。**したがって v1.25.1 に追随する前（#438 まで）は、投稿の口で「従う」が効いておらず、429 が来ると `/http/retry/seconds`（1 秒）間隔で叩き直し（⚠ **`/http/retry/limit: 3` は初回を含む試行回数** ＝ 計 3 回・再送 2 回）、窓が明ける前に使い切ってその枠が落ちる。**⚠ **1 回ぶんの投稿頻度では届かない**（制限は 300 本 / 3 時間・ライブ当日 160 本 / 8 時間・リハーサルも scale 12 で約 162 本 / 40 分）。🔴 **ただし通しを 3 時間以内に 2 回回すと届く**（約 324 本）— ⚠ **リリース手順 4 に「前回の通しの開始から 3 時間空ける」を足した**（Codex の P2）。✅ **上流へ PR を出した**（[`ginseng-core#657`](https://github.com/pooza/ginseng-core/pull/657) — `Retry-After` が無ければ `X-RateLimit-Reset` を読む。⚠ **投稿数の制限の窓（3 時間）は上限を超えるので、入れば待たずに 1 回で諦める側になる**）。✅ **v1.25.1 で入り、2026-09-26 に追随した**（#438・`test/http.rb` の `test_a_429_honours_the_ratelimit_reset` / `test_a_long_ratelimit_reset_gives_up`）— 🔴 **投稿数の制限の窓では、叩き直さずに 1 回で諦める。**⚠ **枠が落ちることは変わらない**ので、下の「3 時間空ける」は外さない。⚠⚠ **ただし成り立つのは直に投稿するときだけ**（v0.7.2 のリリース前レビュー）— **モロヘイヤ経由（本番の既定）では 429 のヘッダが中継されない**（未検証・モロヘイヤの `handle_gateway_error`）、**日付を騙している間は待ちが 0 秒に丸まる**。🔴 **待ちの上限は `/http/retry/max_seconds` = 30 秒に絞った**（既定の 60 だと最悪 210 秒でライブの枠間隔 3 分を超える）。

🔴 **出口の名前が変わった** — ⚠⚠ **ログの出口は `create_message` ではなく `create_entry`。**⚠ **`create_message` はマスク済みの Hash を返すだけで scrub はしない**ので、**テストもそちらを見るように書き換えた。**

🔴 **`alive?` ではなく `alive_state` を上書きする。**⚠⚠ **上流が起動と停止の判断に使うのは `alive_state`**（`abort_if_running!` / `run_restart` / `run_status`）で、⚠ **`alive?` は真偽 2 値の薄い述語にすぎない** — **あちらを上書きしても `run_start` は守れない。**⚠⚠ **身元の判定（#80 の黄 6 ／ `/proc` の argv）は上流に無いので、こちらに残す。**

#### 🔴 追随そのものが 1 件の後退を作った（`ginseng-fediverse`）

⚠⚠ **`TagContainer.to_utf8` が ASCII-8BIT を `encode` の変換元にしている**ため、⚠ **中身が妥当な UTF-8 でも `ValidateError`** になる（実測）。🔴 **`Sequel` / SQLite が非 ASCII を返す形がまさにこれ**なので、**回避策を外した直後にタグが黙って消える形**だった。

✅ **上流へ PR を出した**（`pooza/ginseng-fediverse#265`）。⚠ **こちらは「妥当な UTF-8 のときだけラベルを直す」暫定を置いた**（⚠⚠ **#248 が「採らない」と決めた無条件の `force_encoding` とは別物** — **中身は 1 バイトも変えず `scrub` もしない**）。**上流が入ったら消す。**

⚠ **`HashtagSource#tag` の `strip` が不正なバイト列で落ちる**という**手前の穴**も、これを書いていて見つけた（`create_tags` の rescue が守っていた範囲の外側だった）。

#### ⚠ 確かめ方

🔴 **下見の全文（837 行・`--mc --body`）が追随の前後で 1 バイトも変わらない**（2026-08-24 実測）。⚠⚠ **`v0.2.2..develop` で「本編 107 曲 / カバー 8 / MC 44 枠 / 原稿 48 本」という本番と同じ数字**も変わっていない。⚠ **628 tests / 0 failures・`rubocop` 0 offenses・`rake config:lint` OK。**

⚠⚠ **`rubicon` の `config/local.yaml` への `rake config:lint` は、デプロイの手前でまだ当てていない**（→ #101 の完了条件・`format: uri` の厳格化があるため）。

#### ⚠ `cert:update` は生やしたが `cert/cacert.pem` は持たない（#138）

**`Rakefile` に `Ginseng.load_tasks(environment: Environment)` を 1 行足した**（🔴 **`Makoto::Environment` を渡すこと** — **既定は gem のルートを指し、依存のチェックアウトへ書きに行く**）。

⚠ **`cert/cacert.pem` は置かない**（2026-08-24）。⚠⚠ **上流 `#512` で「無ければ OS の CA ストアに倒れる」ようになった**ので**無害**で、**持つと更新の当番が増える**（🔴 **上流自身が `#515` で当番不在になっている**）。⚠ **固定したくなったら `rake cert:update` を叩けばよい、という状態にしておくのが目的。**
