#!/usr/bin/env bash
# 棚卸し 6.: docs・スキル・メモリの大きさを測る。⚠ 読むだけ。
#
#   .claude/skills/doc-maintenance/scripts/size.sh
#
# 目安は 1 ファイル 60,000 バイト（1 回の Read で読み切れる大きさ）・docs/CLAUDE.md は 600 行（#767）。
# 超えたものに 🔴、目安の 8 割を超えたものに ⚠ を付ける。
set -u
cd "$(git rev-parse --show-toplevel)" || exit 1
limit=60000
memory="$HOME/.claude/projects/-home-pooza-repos-makoto2/memory"
status=0
report() {
  local f=$1 bytes mark=''
  bytes=$(wc -c < "$f")
  if [ "$bytes" -gt "$limit" ]; then mark='🔴'; status=1
  elif [ "$bytes" -gt $((limit * 8 / 10)) ]; then mark='⚠'
  fi
  printf '%8d  %s %s\n' "$bytes" "$f" "$mark"
}
echo '== docs'
for f in docs/*.md docs/archive/*.md; do [ -f "$f" ] && report "$f"; done | sort -rn
echo '== skills'
for f in .claude/skills/*/SKILL.md; do report "$f"; done | sort -rn | head -5
echo '== memory'
for f in "$memory"/*.md; do [ -f "$f" ] && report "$f"; done | sort -rn | head -5
lines=$(wc -l < docs/CLAUDE.md)
if [ "$lines" -gt 600 ]; then echo "🔴 docs/CLAUDE.md は $lines 行（目安 600 行）"; status=1
else echo "docs/CLAUDE.md は $lines 行（目安 600 行）"; fi
exit $status
