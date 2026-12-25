#!/usr/bin/env bash
# 次の Ruby に上げる条件が揃ったかを見る（同期 8.・#825）。⚠ 読むだけ。
#
#   .claude/skills/sync/scripts/ruby.sh [系列]   # 既定は 4.1
#
# ✅ が揃ったら着手できる。⚠ は待ち。取れなかったものは ❓（待ちと区別する）で、終了コード 1。
set -u
series=${1:-4.1}
status=0

fail() {
  echo "❓ $1: 取れなかった"
  status=1
}

if index=$(curl -fsS -m 20 https://cache.ruby-lang.org/pub/ruby/index.txt); then
  latest=$(awk '{print $1}' <<< "$index" | grep -xE "ruby-${series//./\\.}\.[0-9]+" | sort -V | tail -1)
  if [ -n "$latest" ]; then echo "✅ $latest が出ている"; else echo "⚠ Ruby $series の正式版はまだ無い"; fi
else
  fail "Ruby の一覧"
fi

# 実機（x86_64-linux-gnu）向けのビルド済み gem。⚠ 上限は `< 4.1.dev` の形で付く。
for name in sqlite3 nokogiri; do
  if ! line=$(curl -fsS -m 20 "https://rubygems.org/api/v1/versions/$name.json" | jq -er --arg s "$series" '
    def ver: split(".") | map(tonumber);
    [.[] | select(.platform == "x86_64-linux-gnu" and (.prerelease | not))][0]
    | ([.ruby_version | scan("<\\s*([0-9]+\\.[0-9]+)")[0]] | first) as $max
    | (if $max == null or ($max | ver) > ($s | ver) then "✅" else "⚠" end)
      + " \(.number)（Ruby \(.ruby_version)）"'); then
    fail "$name"
    continue
  fi
  echo "${line%% *} $name ${line#* }"
done

for name in ginseng-core ginseng-fediverse; do
  if ! yaml=$(gh api "repos/pooza/$name/contents/.github/workflows/test.yml" -H 'Accept: application/vnd.github.raw'); then
    fail "$name"
    continue
  fi
  if ! grep -qE "^[^#]*ruby:${series//./\\.}([^0-9]|$)" <<< "$yaml"; then
    echo "⚠ $name の CI に $series がまだ無い"
    continue
  fi
  if ! run=$(gh run list --repo "pooza/$name" --workflow test.yml --branch main --status completed --limit 1 \
    --json conclusion --jq '.[0].conclusion // "なし"'); then
    fail "$name の CI の結果"
    continue
  fi
  if [ "$run" = success ]; then echo "✅ $name の CI は $series を含めて緑"; else echo "⚠ $name の CI は $series を含むが、直近の結果は $run"; fi
done
exit $status
