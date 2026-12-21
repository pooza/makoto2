---
name: doc-maintenance
description: makoto2 の docs・スキル・メモリの棚卸し。「棚卸しして」「ドキュメントの陳腐化を見直して」で回す。陳腐化の改善・メモリ→docs の昇格・docs→メモリの退避・公開リポジトリに載った内部情報や原稿の移設・役目を終えた記述のアーカイブ・1 回で読めない大きさのファイルを詰める。不定期・オンデマンド。ユーザーが明示したときだけ使う。
disable-model-invocation: true
---

# docs・スキル・メモリの棚卸し

**不定期・オンデマンド**で回す整備作業（#767）。定期トリガーは設けない。⚠ 毎リリースで足す記録は [release スキル](../release/SKILL.md) の 11.。こちらは**リリースの記録では拾えない、溜まっていく腐り**を回収する。

⚠ **土台は tomato-shrieker の `/doc-maintenance`**（その土台は capsicum の同名のスキル）。makoto2 では前提が違うので、そのまま踏襲しない。

| | tomato | makoto2 |
| --- | --- | --- |
| 利用者向けの正本 | Wiki | **無い**（利用者は Mastodon の向こう側の人）。Wiki の段は持たない |
| 公開リポジトリに載せないもの | インフラの内部情報 | インフラの内部情報（→ chubo2）**と、投稿前の原稿**（→ private の `pooza/makoto-scripts`） |
| メモリ | 1 端末の想定 | **Drive 経由で Mac / Debian が共有**。OS で変わる項目には `(Mac)` `(Debian)` を付ける |

🔴 **外へ書く step を含む**（docs の commit・chubo2 への push）ので、明示呼び出しに限ってある（[ginseng-style の docs/skills.md](https://github.com/pooza/ginseng-style/blob/main/docs/skills.md)）。**直す前に、見つけたものを一覧にして報告し、判断を仰ぐ。**

## 対象

- `docs/*.md`・`docs/archive/*.md`（正本。`docs/CLAUDE.md` は索引で、セッションの最初に全部読まれる前提 → 同期スキルの 1.）
- `.claude/skills/*/SKILL.md` と同梱の `scripts/`
- メモリ（`~/.claude/projects/-home-pooza-repos-makoto2/memory/`・**`MEMORY.md` は自動ロードされる**）
- コードのコメントが docs の節を名指ししている箇所（`docs/<ファイル>「節の名前」`）

## 手順

### 1. 陳腐化

- docs とスキルを通読し、もう成り立たない記述を洗う。grep の手がかり:

  ```sh
  grep -rn -E '予定|未実装|当面|将来|現時点|待ち|まだ|これから' docs .claude/skills --include='*.md' | grep -v '^docs/archive/'
  ```

- ⚠ **Issue 番号を名指しした「〜は #NNN で」「#NNN 待ち」は、その Issue の状態を引いてから直す。**閉じた Issue の番号は経緯の出典として残っているのが普通で、**「これから」と読める文脈のものだけ**が直す対象
- ⚠ **件数・重みを手で書いた文**（「内訳 N 件」「重み N」）は古くなる。数字ではなく数え方（スクリプト・コマンド）を置く（→ メモリ `feedback_stale-counts-in-prose`）
- **必ずコード・GitHub・実機の読み取りで裏を取ってから直す。**推測で断定しない

### 2. メモリ → docs（共有すべき知見の昇格）

🔴 **正本は docs**（`docs/CLAUDE.md`「情報の記載先ルール」）。メモリだけにある情報は最小限にする。

- メモリを走査し、**他端末・他セッション・人間にも役立つ知見**（規約・手順・再発する罠）で、**非公開の情報を含まない**ものを拾う
- 行き先: 設計の理由・罠 → 該当する `docs/*.md`、手順 → 該当する**スキル**、毎回読む必要がある決まり → `docs/CLAUDE.md`、インフラ → chubo2 の `docs/infra-*.md`
- 移したら、メモリ側は消すか、ポインタと非自明な点だけを残す
- **昇格しない**: feedback（Claude 向けの作業ルール）・端末固有の値・本番の実測値のスナップショット
- ⚠ **`MEMORY.md` は 1 行 1 メモリの索引。**説明が実態とずれていないか（「〜まで」の期間など）を見る
- ⚠ **経過ログ（`project_makoto2-kickoff.md`）が太ったら、古い期間を要約するか、docs の記録（リリースの節・`docs/archive/`）へのポインタにする**

### 3. docs → メモリ・private（載せてはいけない記述の退避）

🔴 **makoto2 は公開リポジトリ。**

```sh
git grep -n -I -E 'b-shock\.local|b-shock\.co\.jp|192\.168\.|100\.[0-9]+\.[0-9]+\.[0-9]+|Tailscale|access_token=[^\[]' -- docs .claude README.md config
```

- **資格情報やその在りか・個人のアカウント・端末固有の値・IP アドレス・LAN の構成** → chubo2 の infra-* かメモリの `reference_*` へ移し、docs 側は一般的な書き方に置き換える
- ⚠ **ホスト名（`bydo` / `rubicon`）は手順が動くために要る**ので残す。アドレスは `~/.ssh/config` から引く形（→ 同期スキルの `hosts.sh`）
- 🔴 **投稿前の原稿の本文**（台本・誕生日の原稿・未投稿の朝挨拶）は makoto-scripts へ。docs には slug と性格だけを書く

### 4. 役目を終えた記述のアーカイブ

- 現役で参照しないが、経緯として残す価値があるもの（済んだ版のリリースの記録・リリース前レビュー・リハーサルの記録・閉じた箱の経緯・決着した検討）を `docs/archive/` へ移す
- 移したら、ファイルの冒頭に「アーカイブ（現役運用では参照しない）」と書き、参照元を直す
- ⚠ **「採らない」「再提案しない」と書いた決定は、結論を本体に残す。**丸ごと退かすと、再提案を止めていた記述が「参照しない場所」へ落ちる
- ⚠ **`docs/archive/` は 1 段深いので、相対リンク（`../app/…` → `../../app/…`）を直す**
- ⚠ **コードのコメントや docs どうしが節の名前で参照していないかを先に引く**（リンクではなく本文の文字列なので、壊れてもどの検査にもかからない）

  ```sh
  grep -rn '<ファイル名や節の名前>' app bin lib test config tools seed docs .claude README.md
  ```

### 5. 1 ファイルの大きさ

**目安は 1 ファイル 60,000 バイト・`docs/CLAUDE.md` は 600 行**（2026-12-15・オーナー・#767）。⚠ **CI のガードは無い**ので、ここで測る。

```sh
.claude/skills/doc-maintenance/scripts/size.sh   # 超えたものに 🔴・8 割を超えたものに ⚠
```

- 超えた・迫っているファイルは、大きい順に詰める
- **決着した節** → `docs/archive/` へ移し、本体には見出しと結論だけを残す
- **決着しない節**（落とし穴集・進行中の設計） → 話題ごとの `docs/*.md` へ分け、`docs/CLAUDE.md` の「docs 一覧」に行き先を足す
- ⚠ **閾値の直下で止めない。**次の 1 段落で超えるので、余白を残すところまでやる
- ⚠ **`docs/archive/` も 60KB を守る**（版の系列で割る: `releases-0.md` / `releases-1.md` など）。読み切れないアーカイブは、探しに行ったときに読めない

## 実施後

- docs とスキルの変更は PR にする（`--base develop`）。メモリは Drive で同期されるので commit は要らない。chubo2 の docs は main へ直接（→ メモリ `feedback_chubo2-docs-direct`）
- 大きく動かしたら、`docs/CLAUDE.md` の「docs 一覧」・`MEMORY.md` の索引・`[[リンク]]` の整合を確かめる
- 見送ったもの・ユーザーと決めたことは、次の棚卸しで同じ判断を繰り返さないよう、この SKILL.md に 1 行で残す

## 決めたこと（繰り返さない）

- 2026-12-15（#767）: 目安は 1 ファイル 60KB・`docs/CLAUDE.md` は 600 行。済んだ版の記録は `docs/archive/` へ、生きている設計は話題ごとの docs へ分け、`docs/CLAUDE.md` には決まりと索引だけを残す（オーナー）
- 2026-12-21（#799・#809）: 🔴 `docs/makoto-persona*.md` と `config/chat/persona.md` は、棚卸しを待たず最優先で扱う（オーナー — 読み切れない文書への追記はすべて無意味になる。脆弱性と同じ優先順位）。上限は 50KB で、`test/persona_docs.rb` が CI で落とす。文書に決まりを足したら、指示書への写し漏れを `chat try` で確かめる
