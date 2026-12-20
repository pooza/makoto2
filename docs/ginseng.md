# `ginseng-*` との往復と lint の正本

> 2026-12-15 に `docs/CLAUDE.md` から分けた（#767）。本文の「上記」「下記」は、元の `docs/CLAUDE.md` の並びを指すことがある（節の名前で引く）。

## 🔴 `ginseng-*` との往復（2026-08-21・#139 / #37）

🔴 **新しい版へ追随する手順の正本はスキル [`upstream`](../.claude/skills/upstream/SKILL.md)**（2026-11-05・#539）。この節は分担と、出すときの作法。

⚠⚠ **上流は自走している。**⚠ **要望は Issue か PR で送れば埋もれずに処理される**ので、**makoto2 側で抱え込まない**。規約の正本は [ginseng-style の docs/workflow.md](https://github.com/pooza/ginseng-style/blob/main/docs/workflow.md)。**ここにはそれを毎回読み直さずに済むだけの要点を置く。**

**出すとき:**

- 🔴 **Issue より PR で出す。**⚠⚠ **PR だけ送ってよい** — **受け取った gem 側が Issue を起こして紐づける**（管理の単位は向こうの Issue のまま）。⚠ **再現の文脈を持っているのはこちらなので、往復が減る**
- **PR を出せないときは Issue。**⚠ **再現手順と、どのアプリのどの経路で踏んだか**を必ず書く
- ⚠⚠ **アプリ側リポジトリで回避策を持たない**（分界は変わらない）。⚠ **11/4 に間に合わせるための暫定の塞ぎだけが例外**で、**そのときも上流に出したうえで**（→ 上記の分担表）
- ⚠ **共通の土台（`HTTP` / `Config` / `Logger`）に触る依頼は、もう 1 人の利用者に効く。**`ginseng-core` / `ginseng-fediverse` は **makoto2 と `pooza/tomato-shrieker` が両方引いている**（#37）。🔴 **2026-09-10 から makoto2 は `tag:` で固定**（#291・上流 [`ginseng-style#103`](https://github.com/pooza/ginseng-style/issues/103)）— ⚠⚠ **追いつくときは `bundle update` では上がらない。`Gemfile` の `tag:` を書き換えてから `bundle update ginseng-core ginseng-fediverse`**（⚠ **Dependabot の版上げ PR は `open-pull-requests-limit: 0` で止めてあるので来ない**）。⚠⚠ **横断確認は上流の手順に入った**ので makoto2 から回す必要は無いが、**依頼にはどちらの都合で出したのかを書く**

**追うとき（同期手順 8.）:**

1. **上流から届いた依頼** — makoto2 側の open Issue のうち上流由来のもの。⚠ **マイルストーンが空のまま放置されていないか**（🔴 **#137 / #138 が 2 日埋もれた**）
2. **こちらから出した依頼の状態** — `ginseng-core` / `ginseng-fediverse` / `ginseng-style` の open Issue・PR。⚠⚠ **`waiting:pr` が付いていたら上流は着手しない ＝ 止まっているのはこちら**（`request` ＝ 利用側からの依頼）

    ```sh
    for r in ginseng-core ginseng-fediverse ginseng-style; do
      gh issue list --repo "pooza/$r" --state open --label request --limit 20 \
        --json number,title,labels >| "/tmp/$r-issue.json" || exit 1
      gh pr list --repo "pooza/$r" --state open --limit 20 \
        --json number,title,labels >| "/tmp/$r-pr.json" || exit 1
      jq -r --arg r "$r" '.[] | "\($r)#\(.number) [\(.labels|map(.name)|join(","))] \(.title)"' \
        "/tmp/$r-issue.json" "/tmp/$r-pr.json"
    done
    ```

    🔴 **PR も引くこと。**⚠⚠ **`gh issue list` は PR を出さない**（`gh pr list` が別）。⚠ **依頼は PR で出すのが推奨**なので、Issue しか見ないと**この手順が拾いたかったもの（緑のまま眠っている PR）がまさに漏れる**。⚠ **PR には `request` ラベルが付かないことがある**ので、**PR 側は絞り込まない**

    🔴 **書き出しは `>|`**（#383）— ⚠⚠ **このマシンの zsh は `noclobber` なので、素の `>` だと 2 回目以降は `gh` が走る前に `file exists` で落ち、上流の依頼を 1 件も引かないまま手順 8 を終える**（⚠ **下の「偽のゼロ」と同じ結果が別経路で出る**）。⚠ **見栄えの統一ではないので `>` へ戻さない**

    ⚠⚠ **`gh` を単独で走らせ、終了ステータスを見てから `jq` に渡す。**⚠ **パイプで繋ぐとパイプ全体の状態が `jq` のものになり、ページングの途中で失敗しても「出し終えた分だけ」を全件として読む ＝ 偽のゼロ**（`pooza/ginseng-style#34`）

    🔴 **前回の同期で「まだ眠っていない」と判定した PR は、次の同期の必須確認対象**（2026-09-20 に踏んだ）。⚠⚠ **09-19 の同期では [`ginseng-core#639`](https://github.com/pooza/ginseng-core/pull/639) を「起票は同期の 9 分前なので眠っていない」と書いた**が、⚠ **その判定は 1 日しかもたない** — **翌朝には上流 2 リポジトリで CLEAN のまま 33 時間無音の PR が 7 本**（`ginseng-core` #639 / #640 / #641 / #644 / #645、`ginseng-fediverse` #284 / #285）になっていた。⚠⚠ **「起票が新しい」は「処理されている」ではない。**🔴 **見送るときは PR の番号と「起票からの経過」を同期の記録に残す。**⚠ **残さないと、次の同期でも「この前見た」で流れる**（**流したこと自体が記録に出ない**）。

    ⚠⚠ **記録した番号は、一覧ではなく番号で引き直す**（2026-09-20・Codex の P2）。🔴 **上の `gh pr list` は `--limit 20` で天井を切っている**ので、⚠ **上流の open PR が 20 本を超えた日には、見送った当の PR が一覧から落ちる** — **「記録に残したから次は必ず見る」が成り立たなくなる。**⚠ **番号を持っているので一覧は要らない**が、⚠⚠ **下記「催促の前に状態を取り直す」の形をそのまま使うと足りない**（Codex の P2・4 巡目）— 🔴 **あちらは `state,mergedAt` しか引かないので、open な PR は `OPEN -` としか答えず、「CLEAN のまま何時間無音か」が出ない。**⚠ **2 つは目的が違う**（**あちらは「いま open か」だけ**・**こちらは「眠りに入ったか」の再判定**）:

    ```sh
    # ⚠ 見送った PR を番号で引き直す（リポジトリも番号も置き換える）
    gh pr view "$n" --repo "pooza/$r" \
      --json state,createdAt,updatedAt,mergeStateStatus \
      --jq '"\(.state) \(.mergeStateStatus) 起票=\(.createdAt) 最終=\(.updatedAt)"'
    ```

    🔴 **見るのは `updatedAt`（無音の長さ）と `mergeStateStatus`（緑か）の 2 つ**。⚠⚠ **`createdAt` だけで判断しない** — **前回「起票が新しいから眠っていない」で外したのがこの誤り。**

    ⚠⚠ **ただし `updatedAt` はこちらの催促でも動く。**🔴 **催促した PR は、次の同期で「昨日動いた」に見える** — ⚠ **無音の起点は相手の最後の動きで採る。**⚠⚠ **相手の動きはコメントとは限らない**（Codex の P2・5 巡目）— 🔴 **返事を書かずにコミットを積むことがある**ので、**`comments` / `reviews` だけ見ると「無音」と読んで二重に催促する**:

    ```sh
    gh pr view "$n" --repo "pooza/$r" --json comments,reviews,commits \
      --jq '"comment=\([.comments[].createdAt]|max) review=\([.reviews[].submittedAt]|max) commit=\([.commits[].committedDate]|max)"'
    ```

    ⚠ **レビュースレッドの返信はここに出ない**（🔴 **`pulls/N/comments` の別経路** → 手順 5.）。⚠⚠ **いちばん安いのは、催促した日を記録の側に残しておくこと**（**こちらが書いた時刻は、こちらしか知らない**）。

    ⚠ **2026-09-04 の同期で [`pooza/ginseng-core#624`](https://github.com/pooza/ginseng-core/pull/624)（**`mask_fields` を公開する**）を「緑のまま眠っている」と拾った** — ✅ **ただし催促を書いているあいだにマージされた**（**17:37:51Z**・[v1.23.5](https://github.com/pooza/ginseng-core/releases/tag/v1.23.5)）。🔴 **こちらが状態を取ったのは 17:2x で、45 分古い値のまま催促を投げた。**

    🔴 **催促の前に状態を取り直す**（2026-09-04 に踏んだ）。⚠⚠ **同期の走査と、それに基づいて外へ何かを書く時点は同じではない** — ⚠ **走査は数十分かかることがあり、その間に相手は動く。**🔴 **「open だと分かっている」ではなく「いま open か」を見る。**

    ```sh
    # ⚠ 催促する相手そのものを引く（リポジトリも番号も置き換える）
    gh pr view "$n" --repo "pooza/$r" --json state,mergedAt --jq '"\(.state) \(.mergedAt // "-")"'
    gh issue view "$n" --repo "pooza/$r" --json state,closedAt --jq '"\(.state) \(.closedAt // "-")"'
    ```

    ⚠⚠ **番号を焼き込まない**（Codex の P2）。🔴 **`gh pr view` の位置引数はその PR だけを指す**ので、**別の件を催促するときに `MERGED` と出て、催促する相手を見ないまま歯止めが外れる。**⚠ **Issue を催促することもある**ので、**`gh issue view` の形も並べておく。**

    ⚠ **上流には訂正を入れた。**⚠⚠ **`ginseng-*` はマージしない**（2026-09-04・オーナー）— 🔴 **専任のエージェントがある以上、こちらは催促までで止める。**⚠ **cure-api とは分界が違う**（→ 手順 9.・**あちらは makoto2 のセッションで面倒を見る**）。

    🔴 **催促する相手は「makoto2 を塞いでいるもの」だけに絞る**（2026-09-20・オーナー）。⚠⚠ **眠っている PR が 7 本あった日に、催促したのは 2 本**（[`ginseng-core#639`](https://github.com/pooza/ginseng-core/pull/639) → **#200**、[`ginseng-fediverse#284`](https://github.com/pooza/ginseng-fediverse/pull/284) → **#327**）。⚠ **上流には上流の順番がある**ので、**全部に催促を入れると「どれが急ぎか」がこちらから消える。**

    ⚠⚠ **外す側こそ実測で外す。**🔴 **[`ginseng-core#642`](https://github.com/pooza/ginseng-core/issues/642)（`CommandLine#log_exec` が引数を丸ごと出す）は「利用側が private メソッドを写経している」という起票**だが、⚠ **makoto2 には写経が 1 件も無かった**（`grep -rn log_exec app/ bin/` が終了コード `1` ＝ 0 件）。⚠⚠ **`lib/` を並べない**（Codex の P2・3 巡目）— 🔴 **makoto2 に top-level の `lib/` は無く**（**Ruby は `app/lib/`**）、**無いディレクトリを渡すと `grep` は終了コード `2` で落ちる** — ⚠ **「0 件」と「引けなかった」が同じ見た目になる。**⚠ **「上流が `security` の PR を出している」だけでは、利用側が影響を受ける証拠にならない** — **呼んでいるか・写しているかを引いてから外す。**

    🔴 **待ちが明ける条件は「マージ」とは限らない。**⚠⚠ **#327 (b) が要るのは `ginseng-fediverse#284` のマージではなく、そのマージコミットを含む新しいタグ**（**makoto2 は `Gemfile` の `tag:` で固定しているため** → #291）。⚠ **催促の文面には「何が届けば明けるか」を書く** — 🔴 **書かないと、マージだけ入ってタグが出ない状態で上流の板は片付いて見え、こちらは待ったまま次の同期まで気づかない。**

    ⚠⚠ **ただし条件は「いま満たされていないこと」で書く**（2026-09-20・Codex の P2）。🔴 **この節をいったん「`4bc0d96` を含むタグ」と書いたが、それは `v2.0.0` として出荷済みで、しかも makoto2 のピンは既に `v2.0.1`** — ⚠ **満たされている条件を待ち条件として書くと、次に読む人は「もう明けている」と読んで #327 を着手可能に分類する。**⚠ **同じ間違いは上の「(b) の待ち」の表でも一度やって取り消し線で残してある**（→ 上記「引き上げと『返す』は別の作業だった」）。🔴 **条件は「どのコミットを含むタグか」まで降ろす**（**決着した回の SHA ではなく、直した PR のマージコミット**）。

    ✅ **これで #216 の上流待ちは明けた**（**`Gemfile.lock` は `1.23.3` なので、着手時に引き直す**）。✅ **2026-09-04 に引いて #216 を畳んだ**（**1.23.3 → 1.23.5**・`64f591d` → `d53a18b`・**3 commits**。PR #244）。⚠ **同梱は 1.23.4 だけで、中身は `ginseng-style` v1.1.12 への追随と `Gemfile` / `gemspec` の offense 修正** — 🔴 **依存の下限は 1 つも動いていない**（コメントの位置が変わっただけ）。

    🔴 **上流の PR が入ったら、こちらの Issue は「上流待ち」から「着手できる」へ変わる** — ⚠⚠ **待ちが明けたことは Issue を見ても分からない**（**動いたのは相手の側**）ので、**手順 8. の 2. が唯一の気づき口。**⚠ **2026-09-03 に明けていたのを 09-04 の同期で拾った**（**まる 1 日**）。
3. **ピン留めの現在地** — `Gemfile.lock` の `ginseng-*` のリビジョンが上流 `main` からどれだけ離れているか（→ 上記「上流に追随する当番が無い」）

   🔴 **2026-09-06 の同期で 2 版離れていた**（→ **#257**）。⚠⚠ **`ginseng-core` は `d53a18b`（v1.23.5）のままで、上流は [v1.23.7](https://github.com/pooza/ginseng-core/releases/tag/v1.23.7)**（**v1.23.6 が 09-05 09:48Z、v1.23.7 が同日 12:28Z**）。⚠ **`ginseng-fediverse`（v1.8.31）と `ginseng-style`（v1.1.12）は最新。**

   ⚠⚠ **2 版とも常駐の pid まわり**（**`start` 同士のレースで 2 本立つ** / **空・壊れた pid ファイルで `0` を返していた** / **symlink を辿っていた** / **起動しなかったことがどこにも残らなかった**）。🔴 **`lib/ginseng/daemon.rb` が 129 行動き、`lib/ginseng/daemon/pid_file.rb` が 383 行の新規** — ⚠ **`PidFile` は `Daemon` に `include` されているので、`pid` / `remove_pid` を呼ぶこちらの override は壊れない**（実測）。

   🔴 **ただし「引くだけ」では済まない** — ⚠⚠ **`MakotoDaemon#stoppable?` は「`pid` は `File.read(pid_file).to_i` なので、空も壊れた文字列も `0`」を前提に書いてある**が、**上流の `parse_pid` がその前提を消す**（`pid` は `nil` を返しうる）。⚠ **#198 / #199 と同じ「外した先が同じ挙動か」の確認が要る。**

   ⚠ **リリースノートが「`v1.23.6` を入れたなら `v1.23.7` も入れること」と明記している**ので、🔴 **版を 1 つだけ引かない。**

   ✅ **2026-09-07 の同期では 3 つとも追いついていた** — 🔴 **`ginseng-core` は `b6e736d` ＝ 上流 `main` の HEAD そのもの**（v1.23.7）。⚠ **`ginseng-fediverse` は 2 commits 離れているが、どちらも `ginseng-style` の版上げ**（`Gemfile` と workflow だけで `lib/` は不変）。⚠ **`ginseng-style` は 3 commits 離れているが `docs/workflow.md` の 1 ファイルだけ**（`config/rubocop.yml` 不変 ＝ **`inherit_gem` の判定は変わらない**）。⚠⚠ **どれも引く理由が無い。**

   🔴 **2026-09-15 の同期で、`ginseng-fediverse` の `main` が `lib/` を動かしていた** — ⚠⚠ **[`4bc0d96`](https://github.com/pooza/ginseng-fediverse/commit/4bc0d96)（`lib/ginseng/fediverse/service.rb` +29/-2・こちらが出した [`#273`](https://github.com/pooza/ginseng-fediverse/issues/273) の決着）だが、タグは `v1.8.31`（2026-08-25）のまま。**⚠ **`tag:` で固定しているので引けない。**
   ⚠⚠ **この手順の 3.（ピン留めの現在地）が唯一の気づき口だった** — 🔴 **`gh release view` は `v1.8.31` としか言わない**ので、**リリースだけを見ていると「追いついている」に読める。**⚠ **`gh api repos/<r>/compare/<ピン>...main` まで引いて、`lib/` が動いているかを見る。**
   ✅ **この走査がきっかけで、同じ日のうちに上流が [`v2.0.0`](https://github.com/pooza/ginseng-fediverse/releases/tag/v2.0.0) を出荷し、こちらも引き上げた**（PR #330）。🔴 **「未タグの変更」は放っておくと誰も押さないのではなく、**押す理由が観測されていなかっただけ**だった。**
   ```sh
   # ⚠ リリースではなく main との差分を見る（タグの打たれていない変更は release に出ない）
   # 🔴 ピンは Gemfile.lock から拾う（3 つを手で書き写さない）
   awk '
     /^  remote: https:\/\/github.com\/pooza\/ginseng-/ {
       split($2, u, "/"); r = u[5]; sub(/\.git$/, "", r); pin = ""; next
     }
     r && /^  revision: / {pin = $2; next}
     r && /^  tag: /      {pin = $2; next}
     r && /^  specs:/     {print r, pin; r = ""}
   ' Gemfile.lock | while read -r r pin; do
     gh api "repos/pooza/$r/compare/$pin...main" >| "/tmp/cmp-$r.json" || exit 1
     echo "=== $r（$pin）==="
     jq -r '"ahead=\(.ahead_by)", (.files // [] | map("  \(.filename) +\(.additions)/-\(.deletions)") | .[])' "/tmp/cmp-$r.json"
   done
   ```
   🔴 **`tag:` があるほうを取る**（2026-09-15 に踏んだ）。⚠⚠ **`Gemfile.lock` の `revision:` は、注釈付きタグでは**タグオブジェクトの SHA**であって commit の SHA ではない** — ⚠ **`ginseng-fediverse` の `f6e160a` がそれで、`compare` に渡すと `422 No commit found for SHA`**（実測。**commit は `8b23e09`**）。⚠⚠ **`ginseng-core` の `b6e736d` は素通りした**ので、**1 つで試して「動いた」と決めない。**
   ⚠ **`ginseng-style` は `ref:` 固定なので `tag:` の行が無く、`revision:` が commit の SHA そのもの**（→ 上記「タグではなく SHA で固定する」）。🔴 **だから `tag:` があれば `tag:`、無ければ `revision:` の順で取る。**
   ⚠ **`ginseng-style` も 5 commits 先だったが、動いたのはスキル化まわり**（`docs/skills.md` / `plugins/`）で、🔴 **`config/rubocop.yml` は不変 ＝ `inherit_gem` の判定は変わらない**（→ #300 / `1.0`）。
   ✅ **2026-09-08 も同じ**（**3 つとも上流が 1 コミットも動いていない**）。⚠ **`ginseng-core` は `b6e736d` で `main` の HEAD、`ginseng-fediverse` は `8d6d1fa` まで 2 commits・`ginseng-style` は `c22ac39` まで 3 commits 先で、いずれも前日と同じ差分。**⚠⚠ **`request` ラベルの open Issue も open PR も 3 リポジトリ合わせて 0 件**（**こちらから出した依頼は全部片付いている**）。

   ⚠ **2026-09-13 の夜も引く理由は無い** — 🔴 **`ginseng-core` はピン（v1.23.7 ＝ `b6e736d`）が `main` の HEAD そのもの。**⚠ **`ginseng-fediverse` は 2 → 5 commits に伸びたが、動いたのは `.github/workflows/{release,test}.yml` と `Gemfile` の 3 ファイルだけで `lib/` は不変**（⚠⚠ **距離が伸びても中身の性格は前回と同じ** — 🔴 **「何 commits 離れたか」ではなく「何が動いたか」で決める**）。⚠ **`ginseng-style` は 3 → 4 commits で、増えたのは [`68b06e1a`](https://github.com/pooza/ginseng-style/commit/68b06e1a)（`#106`・スキルの雛形）**。**`config/rubocop.yml` は依然として不変**なので `inherit_gem` の判定は変わらない（→ **#300**・4. も参照）。

   ⚠⚠ **`request` の open は 3 件**（`ginseng-fediverse#273`・`ginseng-style#104` / `#105`）。🔴 **[`ginseng-style#105`](https://github.com/pooza/ginseng-style/pull/105) は `CLEAN` / ruby 3.3・3.4・4.0 の 3 つとも緑のまま、起票（2026-09-11）から 2 日以上眠っている** — ⚠ **同じ日の午前に催促済みなので、夜の同期では状態の確認だけにとどめた**（🔴 **分界は催促まで** → 上記）。⚠⚠ ~~この PR が入らないと、`tag:` で固定した makoto2 が上流の新版に気づく口が無いまま~~（#291・Dependabot は `open-pull-requests-limit: 0`）。🔴 **2026-09-15 に上流に訂正された** — ⚠⚠ **`#105`（`consumers`）が見るのは「利用側が古いタグに刺さっている」だけで、「そもそもタグが出ていない変更」は `releases` ジョブの側**（→ 上記「催促に添えた理由づけのほうが間違っていた」）。⚠ **催促自体は正しく、`bc26670` でマージされた。**

   🔴 **催促は「1 日 1 回まで」ではなく「状態が動いていないことを確かめてから」** — ⚠⚠ **同じ日に 2 度書いても相手の側では何も変わらない**ので、⚠ **押し直すのは日が変わってからでよい。**

   ✅ **2026-09-06 に引いて #257 を畳んだ**（→ 下記「追随した（2026-09-06・#257）」）。⚠⚠ **予想どおり「引くだけ」では済まず 2 件直した** — 🔴 **`alive_state` が「読めない」を `:dead` に化けさせていた**（**上流が名指しで警告している形**）／⚠ **`run_stop` が壊れた pid ファイルを消さなくなった**（**上流が先に止めるので、こちらの `stoppable?` まで来ない**）。
4. **規約の正本が動いていないか** — `ginseng-style` の `docs/workflow.md` / `ruby.md` / `writing.md` と、この docs の記述の食い違い。⚠⚠ **`.rubocop.yml` は `inherit_gem` なので、上流が動けば黙って lint の判定が変わる**（⚠ **こちらは版で固定しているので、動くのは上げた日だけ**）

   🔴 **2026-08-31 の同期で実際に動いていた**（→ **#218**）— ⚠⚠ **v1.1.4 → v1.1.11 の 23 commits で `docs/workflow.md` / `docs/writing.md` / `config/rubocop.yml` が変わり、参照の規約が `tag:` から `ref: <SHA>` になった**（**タグは付け替えられるので固定になっていない**）。⚠ **`Gemfile` / `*.gemspec` を lint 対象に戻す変更も入ったが、こちらの `.rubocop.yml` は `AllCops.Include` を自前で全部書いているので届かない**（⚠⚠ **`inherit_mode` の `merge` は `Exclude` だけ**）。

   🔴 **2026-09-03 の同期でも動いていた** — ⚠⚠ **[`fdcf32d`](https://github.com/pooza/ginseng-style/commit/fdcf32de03050476522416fa753ee1e0734d0561)（`ginseng-style#98`）が `docs/workflow.md` に「Codex の『指摘なし』は 3 通り」を足した**（→ 上記 同期手順 5.）。⚠ **`config/rubocop.yml` は動いていない**ので、🔴 **`inherit_gem` の判定は変わらず、ピンを上げる理由も無い** — ⚠⚠ **規約の正本が動くのは lint だけではない、という形。**

   🔴 **2026-09-04 の同期でも動いていた**（ピンの `ed862dc`＝v1.1.12 から **3 commits**）。⚠⚠ **変わったのは `docs/workflow.md` の 1 ファイルだけ**（`config/rubocop.yml` は不変）なので、⚠ **`inherit_gem` の判定は変わらず、ピンを上げる理由は無い。**⚠ **同日の 2 回目の同期でも同じ 3 commits のまま**（**中身も既に取り込み済みの `#98` / `#39` / `#102`**）— 🔴 **「先へ進んでいる」ことと「取り込むものがある」ことは別。**

   | 上流 | 中身 | こちら |
   | --- | --- | --- |
   | [`#98`](https://github.com/pooza/ginseng-style/pull/99)（`fdcf32d`） | Codex の「指摘なし」は 3 通り・走査は 4 経路 | ✅ **2026-09-03 に取り込み済み** |
   | [`#39`](https://github.com/pooza/ginseng-style/pull/100)（`48d5985`） | 🔴 **ラベル集合をアプリ側にも広げ、`request` は配らない** | ✅ **既に規約どおり**（下記） |
   | [`#102`](https://github.com/pooza/ginseng-style/pull/102)（`c22ac39`） | 🔴 **リアクションは `content == "+1"` で絞る**（bot は先に 👀 を付ける） | ✅ **同期手順 5. に足した**（2026-09-04） |

   ⚠ **`request` を配らない理由**（`#39`）: 🔴 **gem 側の `request` は「利用側プロジェクトからの依頼」＝ 着手順の最優先**だが、⚠⚠ **アプリ側にとっての「依頼」は利用者や別サービスからの要望**で、**同じ名前で意味が反転する。**⚠ **`waiting:pr` は向きが対称なので配る**が、**説明文はアプリ側で「PR 待ち」と中立に書く。**

   ✅ **makoto2 のラベルは 2026-09-04 の実測で規約どおりだった** — **`request` は無く**、**`waiting:pr` の説明文は「PR 待ち。⚠ こちらから着手しない」**（gem 側の「依頼元の PR 待ち」を写していない）。⚠⚠ **`security` / `breaking` / `dependencies` / `refactor` / `size:*` も揃っている。**

   ✅ **2026-09-01 に追随した**（#218 / PR #220）。⚠ **入れたのは v1.1.11 ではなく **v1.1.12**（着手時に引き直したら 1 版進んでいた）。🔴 **`Include` は「届かない」ではなく「こちらで足すかどうかの判断」だった** — **足したので `Gemfile` も lint 対象になった**（89 → 90 files）。⚠⚠ **版を上げるだけの PR を「no-op」と見積もらない** — **v1.1.12 は rubocop 本体を 1.88.2 → 1.90.0 まで引き上げた**（**gemspec の悲観固定は下限でもある**）。

⚠ **取り込むときは同梱物を読む。**`1.15.28` は 3 件同梱で、**狙っていない変更（`HTTP#repeat` の再送対象）が一緒に入った**（#37）。

## ✅ lint の設定は `ginseng-style` が正本（2026-08-20・#131 / PR #132）

**`.rubocop.yml` は [pooza/ginseng-style](https://github.com/pooza/ginseng-style) から `inherit_gem` する**（165 行 → 34 行）。⚠ **ここに残すのは MAKOTO 固有の差分だけ**（`TargetRubyVersion` / `rubocop-sequel` と `Sequel/*` / `seed`・`var` の除外 / `bin/makoto`）。

🔴 **参照は版で固定する**（2026-08-23・上流からの PR #167 を取り込み）。⚠⚠ **`branch: 'main'` のままだと、正本に cop が足された瞬間に、こちらが 1 行もコミットしていないのに次の push で CI が赤くなる**（`NewCops: enable` があるので rubocop 本体の更新でも同じ）。⚠ **上流は `ginseng-core` でこれを実測している**（同じコミットで手元は赤・CI は緑）。

```ruby
gem 'ginseng-style', github: 'pooza/ginseng-style', tag: 'v1.1.4', require: false
```

- ⚠ **版を上げるのは `Gemfile` の 1 行を書き換える明示的な操作になる。**⚠⚠ **上流で設定を変えたら向こうから PR が来る**（今回もそう来た）
- ⚠ **`group :development` だけなので常駐の挙動には 1 行も効かない。**🔴 **`0.4` の `ginseng-core` の追随（#101）とは切り離せる** — **あちらは常駐の挙動が動くのでライブ直前には入れないが、こちらは lint の設定を固定するだけでリスクを減らす方向**なので v0.3.0 に載せた
- ⚠ **残る穴: rubocop 本体の版は浮いたまま**（`pooza/ginseng-style#55`・⚠ **2026-08-28 時点でまだ open**）
- ⚠ **ピンは v1.1.4 のまま、上流は v1.1.10**（2026-08-28 の同期で実測・**6 タグ分**）。🔴 **急がなくてよい** — ⚠⚠ **v1.1.4 → main の 19 commits に `.rubocop.yml` の変更が 1 件も無い**（動いたのは `docs/` / CI / gemspec）ので、**cop の判定は 1 つも変わらない。**⚠ **動いたのは規約の正本のほう**（`docs/workflow.md` が +118 / −10。🔴 **GitHub Actions の参照を SHA 固定にする規約が入った** — ⚠ **makoto2 は `ginseng-style` の composite action を 1 つも使っていない**ので効かない。⚠⚠ **`Gemfile` の gem のピンは従来どおり `tag:` が正しい**）

- 🔴 **共通に見える緩和をこのリポジトリに足さない。**⚠⚠ **足したくなったら `pooza/ginseng-style` に Issue を立てる**（22 リポジトリに散った設定が drift した、というのが正本化の動機）
- ⚠⚠ **`inherit_gem` 先で `AllCops/Include` を書くと継承した配列を「置換」する。**⚠ **`Include: [bin/makoto]` とだけ書くと対象が 87 ファイル → 1 ファイルになり、しかも `rubocop` は緑のまま通る。**`Exclude` は `inherit_mode: merge`、**`Include` は全部書く**
- ⚠ **`return` に多行のチェインを繋がない**（`Layout/MultilineMethodCallIndentation` が 4 スペースを要求する）。**受け皿の変数に置くか 1 行にする** — **cop は切らない**（→ ginseng-style の docs/ruby.md・makoto2 #95）
