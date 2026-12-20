# セッション開始時の同期: 経緯と踏んだ記録（1.〜9.）

> 2026-12-15 に `docs/CLAUDE.md` から分けた（#767）。本文の「上記」「下記」は、元の `docs/CLAUDE.md` の並びを指すことがある（節の名前で引く）。

## セッション開始時の同期手順

🔴 **手順の正本は [.claude/skills/sync/SKILL.md](../.claude/skills/sync/SKILL.md)（スキル `sync`）へ移した**（2026-11-05・#300）。⚠ **「進捗を同期してください」で起動する。手順を足すときはスキルの側だけを直す。**

⚠ **この節に残っているのは、各段の「なぜそうするか」と踏んだ記録**（ほかの節が「同期手順 N.」の番号で指しているので、番号はスキルと揃えたまま残す）。⚠⚠ **手順として頭から通すのはスキルのほう。**

会話の最初に「進捗を同期してください」等の指示があった場合に実行する。

1. **このファイルを読む**（`MEMORY.md` は自動ロードされるので両者の整合性を意識する）
2. **リモートとの同期** — `git fetch origin` を**最初に必ず実行**（リモートが正本。ローカルを信用しない）→ `git log HEAD..origin/develop --oneline` → `git log --oneline -10`
3. `gh issue list --state open` / `gh pr list --state open`

   🔴 **「モンキーテスト待ちで open」の Issue があったら、実機がその版で動いているかを見る**（2026-09-02 に踏んだ）。⚠⚠ **`bydo` は `develop` を追う箱だが、追うのは人がレシピを当てたときだけ** — ⚠ **PR をマージしても、`bin/chubo --nodes=bydo --recipes=makoto2` を叩くまで実機は動かない。**

   🔴 **レシピを当てても常駐が起き直るとは限らない**（2026-09-04 に実測）。⚠⚠ **`bin/chubo --nodes=bydo --recipes=makoto2` はチェックアウトを `0465b97` まで進めたが、`ActiveEnterTimestamp` は 10 時間前のままだった** — ⚠ **`systemctl restart makoto2` を別に叩くまで、動いているのは古いコード。**🔴 **再起動の前に drop-in を確かめる**（`systemctl show makoto2 -p DropInPaths` が空であること → #174）。~~⚠ **そのホストの常駐が `ginseng-core` v1.25.0 以上で動いていると確認できないうちは `restart` を使わない**（#395）~~ ✅ **2026-09-25 に両ホストとも v1.25.0 で起き直したので、この条件は外れた**（→ 下記）。⚠ **起こし直したら 7 枠の登録ログで名前まで見る**（`announcement` / `morning` / `song` / `live-eve` / `live-open` / `live` / `live-close`）。

   ⚠ **#17 / #224 が「翌朝 07:00 から出る」前提で締めてあったのに、`bydo` は 4 commits 前（v0.4.1）のままで、朝挨拶の枠を持つコードが入っていなかった**（`{"scheduler":"heartbeat","version":"0.4.1","jobs":5}` ＝ **`jobs` が 5**）。🔴 **待っている対象が動いていないので、何日待っても結果は出ない。**

   ⚠⚠ **見るのは版そのもの**（`heartbeat` の `version` と `jobs`）。⚠ **「今日はまだ時刻が来ていない」と混ぜない** — **時刻の話は待てば解けるが、版の話は待っても解けない。**

   🔴 **ただし `version` / `jobs` も、版を粗くしか区別しない**（2026-09-04 に踏んだ）。⚠⚠ **同じ `0.5.0` / `jobs <本数>` のまま何コミットでも進む**ので、**「その修正が載っているか」までは答えられない**（⚠ **本数が動くのは枠を足した日だけ** — `0.5` では #17 で 6、#16 で 7）。

   🔴 **チェックアウトと動いているコードは別々にずれる。**⚠ **実測（`bydo`・2026-09-04）**: **チェックアウトは `02dbd34`（`.git/HEAD` の更新が 9/3 18:13:46 JST）だが、常駐の起動は 17:21:54 JST**（`systemctl show makoto2 -p ActiveEnterTimestamp`）— ⚠⚠ **働いているのはチェックアウトより 1 マージぶん古いコード**だった（**差が docs だけだったので実害は無い**）。

   ⚠ **したがって見るのは 3 つ**: 🔴 **`git log -1` は「置いてあるもの」**、**`ActiveEnterTimestamp` は「いつのものが動いているか」**、**`heartbeat` は「その版が何本の枠を持つか」。**⚠⚠ **`git log -1` だけを見ると「マージ済みの修正が実機に載っている」と読み違える。**

   🔴 **見るのはコミットの日時ではなく、HEAD が動いた時刻**（2026-09-04・Codex の P2）。⚠⚠ **`git log -1` の `%cI` は「そのコミットがいつ作られたか」**であって、**いつ実機に置かれたかではない** — ⚠ **古いチェックアウトのまま再起動し、あとから更新した場合、`%cI` より `ActiveEnterTimestamp` のほうが新しくなる**（**まさに拾いたかった「古いコードが動いている」状態が、逆さまに見える**）。

   🔴 **`.git/HEAD` の mtime も使えない**（Codex の P2・3 巡目）。⚠⚠ **`bydo` / `rubicon` はブランチを追うチェックアウト**なので、**`.git/HEAD` の中身は `ref: refs/heads/develop` のまま動かない** — ⚠ **早送りの `pull` は `refs/heads/develop` を書き替えるだけで、`.git/HEAD` に触らない。**🔴 **使うのは reflog**（`git reflog` は HEAD が動いたときだけ書かれる）。

   🔴 **reflog の先頭は取らない。SHA が実際に変わった最新の行を取る**（Codex の P2・4 巡目）。⚠⚠ **同じリビジョンでレシピを当て直しても `checkout: moving from develop to develop` が積まれる**ので、⚠ **先頭を見ると「置き換えたばかり」に見え、動いている常駐を古いと誤診する。**

   ```sh
   # ⚠ ssh 越しの二重クォートを避けるため、スクリプトは標準入力から渡す
   ssh bydo 'sudo -u deploy -i bash -s' <<'SH'
   cd ~/repos/makoto2
   git reflog --date=iso --format='%gd|%H|%gs' \
     | awk -F'|' 'NR>1 && $2 != prev { print prevline; found=1; exit }
                  { prev=$2; prevline=$0 }
                  END { if (!found) print "⚠ SHA が変わった行が reflog に無い（判定できない）" }'
   SH
   ssh bydo 'systemctl show makoto2 -p ActiveEnterTimestamp'
   # 🔴 reflog のほうが新しい ＝ 動いているのは置いてあるものより古い
   ```

   ⚠ **実測（`bydo`・2026-09-04）** — 🔴 **`chubo` のデプロイは `Reset` ＋ 同じブランチへの `checkout` を踏むので、1 回の適用で 2 行残る:**

   ```
   02dbd34 HEAD@{2026-09-03 18:13:46}: checkout: moving from develop to develop  ← ⚠ SHA が動いていない
   02dbd34 HEAD@{2026-09-03 18:13:46}: branch: Reset to origin/develop           ← 🔴 ここが実際の移動
   ea5e464 HEAD@{2026-09-03 17:21:09}: checkout: moving from develop to develop
   ea5e464 HEAD@{2026-09-03 17:21:09}: branch: Reset to origin/develop
                       ActiveEnterTimestamp = 17:21:54  ← 常駐はこちらで起きたきり
   ```

   ⚠⚠ **17:21 の適用は再起動まで行ったが、18:13 の適用は作業木だけ進めて常駐を起こし直していない。**

   ⚠ **2026-09-07 の同期でも同じ形だった** — 🔴 **チェックアウトは `7fcc63c`（reflog 20:35:53）だが、`ActiveEnterTimestamp` は同日 14:09:59** ＝ **常駐が読んだのは `8eb8ec7`。**⚠⚠ **今回も差分は `docs/` と `tools/` だけ**（`tools/morning_profile.py` / `docs/makoto-persona.md` / `docs/makoto-legacy.md`）で、**`app/` は 1 行も動いていない**ので実害は無い。

   ✅ **2026-09-08 の同期ではずれが無かった** — **reflog `2026-09-07 10:20:45 JST`（`ad693bb`）に対し `ActiveEnterTimestamp` は `10:21:01 JST`。**⚠ **16 秒後なので、レシピを当てた回にそのまま再起動まで行っている。**

   🔴 **ずれる回とずれない回の違いは「レシピを当てたか」ではなく「そのあと `restart` を叩いたか」** — ⚠⚠ **3 回ぶんの実測（09-04 / 09-07 はずれ、09-08 は一致）が全部この線で説明できる。**⚠ **`chubo` は作業木を進めるだけなので、既定はずれる側。**

   ⚠ **なお `develop` は [`510d6a5`](https://github.com/pooza/makoto2/commit/510d6a5) まで進んでいたが、`bydo` は `ad693bb` のまま**（レシピ未適用）。⚠⚠ **差分は `docs/CLAUDE.md` の 1 ファイルだけ**なので、上記の許可リストどおり当て直していない。🔴 **「チェックアウトが `develop` の HEAD より古い」ことと「常駐がチェックアウトより古い」ことは別の問い** — **前者はレシピ、後者は再起動の話。**

   🔴 **「ずれている」と「効いていない」は別。**⚠⚠ **ずれを見つけたら、次に見るのは差分の中身**（`git log <常駐の SHA>..<チェックアウトの SHA> --name-only`）。

   🔴 **省いてよいのは許可リストの側**（Codex の P1）。⚠⚠ **「`app/` が動いていなければ要らない」と書くと、`config/` / `Gemfile` / `Gemfile.lock` / `bin/` が動いた回まで「古いままで正しい」と読める** — ⚠ **設定も gem も常駐が起動時に読む**ので、**枠の時刻や上流の修正が載らないまま動き続ける。**

   ⚠ **したがって、再起動を省いてよいのは差分が `docs/` と `tools/` と `README.md` に閉じているときだけ**（🔴 **どれも常駐が読まない**）。⚠⚠ **1 つでも外に出たら `systemctl restart makoto2` まで行く**（→ その前に drop-in の確認）。

   ⚠ **`ginseng-core` v1.25.0 を跨ぐときだけ `restart` ではなく stop → start で当てる、という節があった**（#395）。✅ **2026-09-25 に `rubicon` も v1.25.0 で起き直し、両ホストとも条件に当たらなくなったので消した**（🔴 **残すと `restart` の既定が崩れる**）。⚠ **経緯と確かめた 3 点は #395 と、下記「v0.7.0 をリリースし、本番へ入れた」。**

   🔴 **`README.md` は 2026-09-13 の夜の同期で足した** — ⚠⚠ **許可リストが `docs/` と `tools/` の 2 つだけだったので、`bydo` の差分（`README.md` ＋ `docs/` 2 ファイル）が形のうえでは「当て直す側」に落ちていた。**⚠ **実測で `app/` / `lib/` / `bin/` / `config/` のどこからも参照されていない**（`grep -rn README` が 0 件）。

   ⚠ **足すのは許可リストの側で、判定の向きは変えない**（→ 上記の Codex の P1）。🔴 **「常駐が読まないから要らない」と一般化して書くと、`config/` / `Gemfile` / `bin/` まで同じ理屈で省ける形になる** — ⚠⚠ **読まないと確かめたものを 1 つずつ名前で足す。**

   🔴 **本数で切らない**（Codex の P2・5 巡目）。⚠⚠ **`-n 30` を付けていたが、1 回の適用で SHA の動かない行が 2 行積まれる**ので、⚠ **同じリビジョンで 15 回当て直すと窓の外へ押し出され、パイプが黙って何も出さない。**🔴 **黙った結果を「ずれていない」と読むと、古い常駐を見逃す** — **上限を外し、見つからなければそう言わせる**（`END` の行）。⚠ **reflog は既定 90 日で期限切れになる**ので、**全部歩いても大きくならない。**

   ⚠ **これでも間に合わせ**（🔴 **reflog は「置き換えた時刻」であって「常駐が読み込んだ SHA」ではない**）。⚠⚠ **確実な形は「起動時に読み込んだ SHA を常駐自身がログに出す」** — ✅ **#242 で入った**（2026-09-17・`0.6` から）:

   ```sh
   ssh bydo 'sudo -u deploy -i bash -lc "cd ~/repos/makoto2 && bin/makoto status"' | head -2
   # running (PID 209791, revision 1a2b3c4)   ← 🔴 常駐が起動時に読み込んだもの
   # jobs: 7 (announcement, morning, song, live-eve, live-open, live, live-close)
   ```

   🔴 **`revision` と `git log -1 --format=%h` が違えば、動いているのは置いてあるものと別のコード**（**次に見るのは差分の中身** → 下記）。⚠⚠ **`rubicon` は `0.6` をリリースするまで `revision` を出さない**ので、**それまでは上の reflog の形で見る**（**`(unknown)` は「ずれていない」ではない**）。

   🔴 **届かなかったら、まず VPN を確かめる**（2026-09-06 に踏んだ）。⚠⚠ **`bydo` / `rubicon` は自宅 LAN の中の箱で、名前を引くのもその LAN の DNS**（→ 上記「実行環境」・**アドレスと接続情報の正本は chubo2 のインフラノート**）。⚠ **LAN の外（テザリングなど）からは名前解決の段階で落ちる。**

   ⚠⚠ **その日は「実機は見られない」と判断して、モンキーテスト待ちを全件持ち越そうとした** — 🔴 **誤りだった。**⚠ **自宅 LAN 宛ての VPN が用意してあり、繋いだら 3 点とも普通に見えた**（**同じセッションの中で、同じホスト名が引けるようになった**）。

   🔴 **「名前が引けない」は「届かない」ではない。**⚠⚠ **経路が 1 つしか無いと決めてかかると、持ち越す必要のない仕事を持ち越す** — ⚠ **持ち越しは Issue が閉じない形で残るので、次の同期まで丸ごと遅れる。**

   ⚠ **判定は名前解決で足りる**（🔴 **引けなければ VPN を繋ぐ**）:

   ```sh
   # ⚠ ホスト名は ~/.ssh/config の Host 行から取る（このリポジトリには書かない）
   host=$(awk '/^Host[[:space:]]+bydo/ {print $2; exit}' ~/.ssh/config)
   if [ -z "$host" ]; then
     echo '⚠ ~/.ssh/config に bydo の Host 行が無い。判定できない' >&2
   elif ! getent hosts "$host" >/dev/null; then
     echo '⚠ 名前が引けない。VPN を繋いでから、もう一度この判定を通す'
   fi
   ```

   ⚠⚠ **変数が空のまま `getent` に渡さない**（Codex の P2・2 巡目）。🔴 **`getent hosts ""` は 2 で落ちる**ので、⚠ **LAN の中に居ても「外」と答え、モンキーテストを丸ごと持ち越してしまう。**

   🔴 **`Host` 行の突き合わせを完全一致に「直さない」**（2026-09-20 に踏んだ）。⚠⚠ **`~/.ssh/config` の `Host` 行は FQDN**（`bydo.b-shock.local` / `rubicon.b-shock.local`）なので、**`$2 == "bydo"` で引くと 1 件も当たらず「`Host` 行が無い ＝ 判定できない」と答える。**⚠ **上の `/^Host[[:space:]]+bydo/` が前方一致なのはそのため**で、⚠⚠ **前方一致に見える書き方は「雑だから締めよう」と触られやすい** — **触ると、VPN の要否を毎回「判定できない」で返す。**

4. **Dependabot セキュリティアラート** — 🔴 **`state=open` で絞る**

   ```sh
   gh api repos/pooza/makoto2/dependabot/alerts -X GET -f state=open --jq 'length'
   ```

   🔴 **絞らないと `fixed` も返る**（2026-09-08 に踏んだ）。⚠⚠ **ここは長く `gh api .../dependabot/alerts` とだけ書いてあった** — ⚠ **`length` だけを見ると「未解決 1 件」に読めるが、実測は `fixed: 1` / `open: 0`** で、**塞がったアラートを数えていた**（`json` の [GHSA](https://github.com/pooza/makoto2/security/dependabot/1)・2026-08-09 起票・とっくに `2.21.2` へ上がっている）。

   ⚠ **向きは「見逃す」ではなく「無いものを見る」**なので、**手順が止まる・要らない調査が生える**という壊れ方をする。⚠⚠ **`bundler-audit` と食い違ったら、まずこれを疑う**（**あちらは `Gemfile.lock` の現在値しか見ないので `fixed` を出さない**）。
5. **Codex レビューコメント** — 🔴 **最近マージされた PR と、いま open な PR の両方**の `chatgpt-codex-connector[bot]` コメントを確認し、①未返信 → 対応判断して返信＋リアクション ②返信済みリアクション未付与 → `+1` を付ける ③両方済み → 完了。**返信とリアクションの両方揃って「完了」**

   🔴 **open PR を入力に入れる**（2026-09-07・Codex の P1）。⚠⚠ **ここは長く「最近マージされた PR」だけを見ると書いてあった** — ⚠ **未返信の指摘がいちばん残りやすいのは open PR のほう**（**マージした PR は、マージする前に一度読んでいる**）。🔴 **実際この日の 2 件はどちらも open PR に付いていた。**

   🔴 **走査の対象は `makoto2` だけではない**（2026-09-07 に足した）。⚠⚠ **`pooza/makoto-scripts`（原稿の正本・#224）にも Codex が付く** — ⚠ **同じ日に両方の open PR に P2 が 1 件ずつ、未返信のまま残っていた**（[`makoto2#263`](https://github.com/pooza/makoto2/pull/263)・[`makoto-scripts#12`](https://github.com/pooza/makoto-scripts/pull/12)）。

   ⚠⚠ **手順 7〜9 が名指ししているのは `chubo2` / `ginseng-*` / `cure-api` で、`makoto-scripts` はどこにも入っていなかった** — 🔴 **「makoto2 の一部のような気がする」リポジトリほど、一覧から落ちる。**⚠ **分界は `cure-api` と同じ**（**こちらがマージまでやる**）。

   ✅ **2026-09-08 の同期では未返信が 1 件も無かった**（**`makoto2` の [#263](https://github.com/pooza/makoto2/pull/263)〜[#269](https://github.com/pooza/makoto2/pull/269) と `makoto-scripts` の [#10](https://github.com/pooza/makoto-scripts/pull/10)〜[#12](https://github.com/pooza/makoto-scripts/pull/12) を 4 経路で走査し、**返信 ＋ 👍 が全件揃っていた）。⚠ **この手順を足してから初めて。**

   🔴 **ただし「open PR を見る」はこの日は空振りだった** — ⚠⚠ **open な PR は [#232](https://github.com/pooza/makoto2/pull/232)（常設の `develop → main`・`0.5`）1 本だけで、4 経路とも 0 件**（review も インライン も issue コメント も リアクションも無い）。

   ⚠ **これは走査の失敗ではなく、Codex の走り方の帰結**（→ 下記「自動のレビューは PR を開いた時・draft を ready にした時しか走らない」）。🔴 **リリース用の PR は数週間開いたまま `develop` の更新を受け続ける**ので、**開いた瞬間に 1 回走ったきり、以後どれだけコミットが積まれても対象にならない。**

   ⚠⚠ **したがって #232 の 0 件を「走査が効いていない」とも「レビュー済み」とも読まない** — 🔴 **見るべきものが最初から無い**。⚠ **手順 5 の当たりが出るのは、`develop` へ向けた作業 PR が open で残っている日のほう。**

   ✅ **2026-09-13 の夜の同期でも未返信 0 件** — ⚠ **直前の 2026-09-08 も 0 件だった**（→ 上記）。**`makoto2` の [#303](https://github.com/pooza/makoto2/pull/303) / [#318](https://github.com/pooza/makoto2/pull/318) / [#319](https://github.com/pooza/makoto2/pull/319) / [#320](https://github.com/pooza/makoto2/pull/320) と `makoto-scripts` の [#13](https://github.com/pooza/makoto-scripts/pull/13) を 4 経路で走査**（インライン 12 件すべてに返信 ＋ 👍）。⚠ **open PR は両リポジトリとも 0 本**（**リリース PR #303 がマージされて常設の #232 が無くなった**）。

   🔴 **#303 だけ PR への Codex の 👍 が無い**（他の 4 本には付いている）。⚠⚠ **これは走査漏れではない** — ⚠ **指摘 3 件で終わり、そのあと `@codex review` を押していないので「指摘なしで終わった巡」が 1 度も無い**（→ 下記「👍 は『ある巡が指摘なしで終わった』印」）。🔴 **PR へのリアクションの有無で「片付いたか」を判定しない** — **判定はインラインの返信 ＋ そこへの 👍。**

   ⚠ **どちらも「レビューが着いたのがセッションの終わり際」という形だった** — 🔴 **最後のコミットの 2 分後にレビューが着き、その日のうちに誰も読まなかった。**⚠⚠ **`@codex review` を押し直す必要は無い**（**自動のレビューはもう走っている**）が、🔴 **「open のまま残しておけば次のセッションが拾う」は、手順 5 が open PR を見ていて初めて成り立つ**（→ 上記）。

   🔴 **走査は 4 経路**（2026-09-03 に直した・上流 [`ginseng-style#98`](https://github.com/pooza/ginseng-style/issues/98) が規約の正本を動かした）— **`pulls/N/reviews`**（本文）・**`pulls/N/comments`**（インライン）・**`issues/N/comments`**・🔴 **`issues/N/reactions`**。⚠⚠ **4 つ目を見ていなかった。**

   🔴 **4 つ目は `content` と `user.login` の両方で絞る**（2026-09-04 に足した・上流 [`ginseng-style#102`](https://github.com/pooza/ginseng-style/pull/102) ＋ Codex の P2）。⚠⚠ **bot は結果より先に 👀（`eyes`）を付ける** — **`.user.login` だけで絞ると「レビューが着いた」が PR 作成の数秒後に成立する。**⚠ **逆に `content` だけで絞るのも足りない** — 🔴 **同じ 👍 は人でも別の bot でも付けられる**ので、**Codex の結果だと言い切れない**（⚠⚠ **一覧の `.reactions["+1"]` は誰が付けたかを持たないので、候補を絞る用途にしか使えない**）。

   ```sh
   gh api --paginate "repos/pooza/makoto2/issues/$n/reactions" \
     --jq '.[] | select(.user.login == "chatgpt-codex-connector[bot]" and .content == "+1") | .created_at'
   ```

   ⚠⚠ **`--paginate` を落とさない**（Codex の P2）。🔴 **既定は 1 ページだけ**なので、**リアクションが 1 ページを超えた PR では Codex の 👍 を取りこぼし、「結果がまだ来ていない」と誤って読む。**

   ⚠ **上流の実測: PR 作成 `07:42:04` → bot の `eyes` `07:42:10`、その時点で review / インライン / issue コメントはすべて 0 件。**🔴 **`eyes` は「読み始めた」の合図であって成果物ではない**ので、⚠⚠ **終了条件に入れない**（入れるなら「まだ来ていない」側の傍証として使う）。

   🔴 **巡ごとに見る。マージは「片付いた」の証拠にならない**（2026-09-04 に踏んだ）。⚠⚠ **PR #238 は 1 巡目の P1 に返信 ＋ 👍 まで済ませたあと、2 巡目（`cbaf0a4`）の P1 / P2 の 2 件が未返信・未リアクションのままマージされていた** — ⚠ **その後 `@codex review` を押し直した 3 巡目が「指摘なし」で返っている**ので、🔴 **PR 全体を見ると「最後は緑」に見える。**

   ⚠⚠ **`Reviewed commit:` が巡を指す。**⚠ **同じ PR に複数の巡があるときは、巡ごとに未返信のインラインが無いかを見る** — **後の巡が「指摘なし」でも、前の巡の指摘は消えない**（🔴 **後の巡が見ているのは後のコミット**）。

   ⚠ **リアクションを 1 件も落とさずに読むなら `content` ごと出す**のが早い（絞る前に何が付いているかを見る）:

   ```sh
   gh api --paginate "repos/pooza/makoto2/issues/$n/reactions" \
     --jq '.[] | "\(.content) by \(.user.login) at \(.created_at)"'
   ```

   🔴 **「レビューが 1 件も付かない PR がある」（2026-08-31）は誤りだった。**⚠⚠ **PR #215 / #217 には Codex の 👍 が付いている**（実測: `#215` = 2026-08-29T07:19Z / `#217` = 2026-08-30T16:30Z、どちらも `chatgpt-codex-connector[bot]` の `+1`）。⚠ **review も issue コメントも作られないので、その 2 つだけを見ると「何も無い」に見えていた** — 🔴 **見ていなかった経路が 1 つあった、というだけの話。**

   ⚠⚠ **Codex 自身の説明文がそう書いている** — *"If Codex has suggestions, it will comment; otherwise it will react with 👍."*（PR に必ず貼られる `About Codex in GitHub` の中）。⚠ **こちらの docs はその一文を読まずに「観測できるのは review と comment だけ」と書いていた。**

   🔴 **ただし 👍 は「この PR に指摘が無かった」ではない。「ある巡が指摘なしで終わった」印**（上流の実測 — 指摘 6 件の `ginseng-core#607` にも付いている）。⚠⚠ **リアクションは 1 ユーザー 1 個なので巡ごとには増えない** — ⚠ **`created_at` だけが巡を指す。**🔴 **「👍 が付いている ＝ 見なくてよい」ではない**（インラインは別に見る）。

   ⚠ **実測（2026-09-03・makoto2 全 PR 107 本を 2 リクエストで並べた）**: 👍 付き **46 本**。⚠⚠ **件数で窓を切らず `--paginate` で全部並べてから絞る。**

   ```sh
   gh api --paginate 'repos/pooza/makoto2/issues?state=all&per_page=100' >| /tmp/issues-raw.json \
     || { echo '走査に失敗した。結果を信用しないこと' >&2; exit 1; }
   jq -s add /tmp/issues-raw.json >| /tmp/issues.json
   jq -r '.[] | select(.pull_request) | select(.reactions["+1"] > 0) | .number' /tmp/issues.json
   ```

   ⚠⚠ **「取り残しはないか」と「そもそも発火しているか」は別の問い。**⚠ **前者はインラインの走査で足りる**（👍 だけの巡は処理するものが無い）が、🔴 **後者はリアクションまで見ないと答えられない。**

   ⚠⚠ **それでも「実行の signal」そのものは無い**（Codex は check run を作らない）。⚠ **`test` の緑と混同して「見てもらった」と読まない**し、**「走っていない」と決めて待ち続けもしない**（**数分待って付かなければ進めてよい**）。

   🔴 **ただし「走らせて観測する」ことはできる**（2026-09-01・PR #220）。⚠⚠ **`@codex review` とコメントすると、指摘がゼロでもその旨が issue comment で明示される** — 実測: **`Codex Review: Didn't find any major issues. 👍` ＋ `Reviewed commit: 095da25`**（⚠ **review ではなく issue comment で来る**ので、`gh pr view --json reviews` だけを見ると拾えない）。⚠ **自動のレビューは PR を開いた時・draft を ready にした時しか走らない**ので、**後から積んだコミットは対象外** — 🔴 **押し直したいときは自分でコメントする。**
6. **Sentry**（2026-09-17 導入・#28・プロジェクト `makoto2`）— `sentry-cli issues list --project makoto2` で未解決を確認し、判断をコメントに記録。⚠ **DSN の置き場の正本は chubo2 の `docs/infra-services.md`**（各ホストの `config/local.yaml` の `sentry.dsn`）
7. **`pooza/chubo2` の同期確認** — `git fetch origin` + `docs/infra-note.md` の変更、open Issue の変動。あわせて **MAKOTO に関係する chubo2 Issue**（実行環境の CT、cure-api の公開露出、モロヘイヤの webhook 経路など）を拾い、makoto2 側の作業の前提になっていないか確認する

   ⚠⚠ **open / `updatedAt` だけで「動いていない」と判断しない。必ずコメントまで読む。**⚠ **chubo2 は「作業は完了、モンキーテスト待ちで open」を常用する**（makoto2 のラップアップ規約と同じ）ので、**`updatedAt` が示すのは「何か書かれた」であって「まだ着手していない」ではない。**

   ⚠ **2026-08-15 に実際に踏んだ** — `pooza/chubo2#160`（dev25 の `@makoto`）を「2026-08-13 起票のまま動いていない」と報告したが、⚠⚠ **その `updatedAt` は「✅ 実行完了」コメントが付いた時刻**だった。**同じ日に `#104`（`rubicon`）も「未作成」と報告したが、箱は 2026-08-08 にできていた**（infra-note の表にある）。⚠ **どちらも makoto2 の docs が古いまま残っていたのを鵜呑みにしたのが元**なので、**docs と Issue が食い違ったら Issue のコメントと infra-note を正とする。**

   ⚠ **前セッションの締めも読む。**「次は〜」と書いてあれば、**そこが前提の答え合わせになる**（このときも「前提はもう揃っています」と書いてあった）。
8. 🔴 **`ginseng-*` の追跡**（2026-08-21・#139）— 下記「`ginseng-*` との往復」の 4 点を見る
9. 🔴 **`pooza/cure-api` の同期確認**（2026-08-21・#139）— open Issue / PR と、makoto2 が使うエンドポイントの変更。⚠⚠ **とくに「緑のまま眠っている PR」**

   ⚠ **makoto2 は cure-api の最大の消費者なので、cure-api の面倒も makoto2 のセッションで見る**（2026-08-21・オーナー）。⚠ **7. の chubo2 と同じ注意** — open / `updatedAt` だけで判断せず、コメントまで読む。

   🔴 **実際に 2 日眠っていた**（2026-08-21 に発見）: `pooza/cure-api#338`（`.rubocop.yml` の `inherit_gem` 化）は **`CLEAN`・`test` 緑・レビューコメント無し**で、**マージを押す人がいないだけ**だった。⚠⚠ **CI が赤いから止まっていたのではなく、誰も見ていなかった。**

   🔴 **同じ形が繰り返している。この手順は「たまに当たる」ものではない** — ⚠⚠ **2026-08-21（#338）・08-26（#345）・08-29（#347 / #346）・09-04（#357）・09-05（#358）と、拾うたびに眠っている。**⚠ **いずれも `MERGEABLE` / `CLEAN` / `test` 緑・レビュー無し**で、🔴 **止まっている理由は毎回「押す人がいない」だけ。**

   ⚠ **`0.5` 以降もここは makoto2 のセッションで見る**（2026-08-21・オーナー）。⚠⚠ **`ginseng-*` とは分界が違う** — 🔴 **あちらは専任のエージェントがあるので催促までで止めるが、cure-api はこちらがマージまでやる**（→ 手順 8.）。

   🔴 **`MERGEABLE` / `CLEAN` は「押せば入る」であって「押してよい」ではない**（2026-09-06 に踏んだ）。⚠⚠ **[`pooza/cure-api#360`](https://github.com/pooza/cure-api/pull/360) は `test` 緑・`CLEAN`・人のレビュー無しで、一覧では「緑のまま眠っている」に見えた** — ⚠ **実際は Codex の P1 が 1 件、未返信のまま付いていた。**

   ⚠ **`gh pr list` の `mergeStateStatus` は Codex を見ない**（⚠⚠ **Codex は check run を作らない** → 手順 5.）。🔴 **したがって手順 9. で拾った PR にも、手順 5. の 4 経路を当ててからマージする。**

   ⚠⚠ **中身は「宣言を足したら副作用が付いてきた」形だった** — 🔴 **`ginseng-core` の `Bundler.require`（`lib/ginseng.rb`）が、`Gemfile` に書いただけの `sinatra` を素で読む**ので、**`require:` を書かないとクラシックモードが入る**（**トップレベルの `Sinatra::Delegator` と `at_exit` のランナー**）。⚠ **実測でトップレベルの `get` への応答が `false` → `true` に変わっていた**（✅ **`require: 'sinatra/base'` で戻して緑のままマージ**）。⚠⚠ **`ginseng-*` を使うアプリ全部に効く形。**

   ✅ **2026-09-07 も 1 本拾ってマージした** — [`pooza/cure-api#361`](https://github.com/pooza/cure-api/pull/361)（`ginseng-core` `d53a18b` → `b6e736d` ＝ **1.23.5 → 1.23.7**・**起票から約 4 時間**・`CLEAN` / `test` 緑）。⚠⚠ **今回は 4 経路とも 0 件**（**Codex の 👍 すら付いていない**）。🔴 **makoto2 が同じ版で 2 件直したのと違い、cure-api は引くだけで済んだ** — ⚠ **[`PumaDaemon`](https://github.com/pooza/cure-api/blob/develop/app/lib/cure_api/puma_daemon.rb) は `command` と `self.disable?` しか override していない**ので、**上流の `parse_pid` が壊す「`pid` は `to_i` なので `0`」という前提を持っていない**（→ #257）。⚠⚠ **同じ gem を引いても、影響は「どこを override しているか」で決まる。**

   🔴 **2026-09-08 の同期では 0 本だった** — ⚠⚠ **`#338`（08-21）から `#361`（09-07）まで、拾うたびに 1 本以上あった連続が初めて途切れた。**⚠ **open PR 6 本（#319〜#323 / #328）は全部 dependabot で、`test` 赤か衝突**（下記の #326 由来）。

   ⚠⚠ **「無かった」を確かめるには `mergeStateStatus` だけでは足りない** — 🔴 **`#328` は `UNKNOWN`** で、**これは「押せない」ではなく「GitHub がまだ判定していない」**（⚠ **長く触られていない PR で出る**）。⚠ **`gh pr checks <n>` まで引いて初めて `test fail` と分かった**（3m40s で失敗）。

   ```sh
   # ⚠ mergeStateStatus が UNKNOWN / UNSTABLE のものは checks まで引く
   gh pr checks "$n" --repo pooza/cure-api
   ```

   🔴 **`UNKNOWN` を「眠っているかもしれない」に寄せて数えない**（⚠⚠ **`CLEAN` でないものを全部「赤」に寄せるのも同じく誤り**）— ⚠ **どちらも実測を 1 回引けば決まる。**

   ✅ **2026-09-13 の夜の同期でも 0 本**（⚠ **2026-09-08 と同日午前も 0 本** — 🔴 **#338 から #361 まで続いた「拾うたびに 1 本以上」は 09-08 で途切れたまま**）。⚠ **open PR 6 本（#319〜#323 / #328）は全部 dependabot で、`DIRTY` 4 本・`UNSTABLE` 2 本** — 🔴 **`UNSTABLE` の #321 / #328 は `gh pr checks` まで引いて `test fail` を確認済み**（#326 由来）。⚠⚠ **`CLEAN` は 1 本も無い。**

⚠ **残る open PR は「眠っている」のとは別物**（2026-09-04 の実測）。🔴 **#319〜#323 / #328 は `test` 赤か衝突**で、⚠⚠ **原因は [`pooza/cure-api#326`](https://github.com/pooza/cure-api/issues/326)（テストが GAS へ実通信していてネットワーク起因で赤くなる）** — **押せば入る状態ではない。**⚠ **「緑のまま眠っている」と混ぜて数えない。**
