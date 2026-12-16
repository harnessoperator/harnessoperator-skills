#!/usr/bin/env bash
# harnessoperator-skills — which checkpoint files are this session's. /summary and
# /checkpoint read their sources through this, so another session's work never reaches
# them as if it were this one's: a repo's folder is shared by every session on it, and
# a summary that merged a neighbour's CHECKPOINT.md showed the user work they never did.
#
# Usage: checkpoint-own.sh [--print]
#   Lists the folder (checkpoint-dir.sh) and sorts its files by their "session:" line:
#     own:          CHECKPOINT.md, latest.md and the newest dated summary of this session
#     other:        another session's CHECKPOINT.md or latest.md (id, path, age)
#     unattributed: a CHECKPOINT.md from before files carried a session line
#   --print also prints the own files' contents, each under a "==> path <==" header, so
#   the command never has to open the folder itself.
# Needs $CLAUDE_CODE_SESSION_ID; without it every file is "unattributed".
# Tests: bash tests/test-checkpoint.sh

d=$(bash "$(dirname "$0")/checkpoint-dir.sh") || exit 1
s=${CLAUDE_CODE_SESSION_ID//[^A-Za-z0-9_-]/}
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
age() { local x=$(( $(date +%s) - $(mtime "$1") )); [ $x -lt 3600 ] && echo "$((x / 60))m" || { [ $x -lt 86400 ] && echo "$((x / 3600))h" || echo "$((x / 86400))d"; }; }
# owner <file>: the id on its "session:" line (the first few lines only), or nothing.
owner() { head -5 "$1" | sed -n 's/^session: *\([A-Za-z0-9_-]*\).*/\1/p' | head -1; }

echo "folder: $d"
own=()
for f in "$d/CHECKPOINT.md" "$d/latest.md"; do
  [ -f "$f" ] || continue
  o=$(owner "$f")
  if [ -n "$s" ] && [ "$o" = "$s" ]; then own+=("$f"); echo "own: $f ($(age "$f") old)"
  elif [ -n "$o" ]; then echo "other: ${o:0:8} $f ($(age "$f") old)"
  else echo "unattributed: $f ($(age "$f") old)"; fi
done
# latest.md is whichever session compacted last, so also name this session's own newest
# dated summary when latest.md is someone else's.
if [ -n "$s" ]; then
  dated=$(ls -t "$d"/20*_"$s".md 2>/dev/null | head -1)
  if [ -n "$dated" ] && ! grep -qF "session: $s " "$d/latest.md" 2>/dev/null; then
    own+=("$dated"); echo "own: $dated ($(age "$dated") old)"
  fi
fi
[ ${#own[@]} -eq 0 ] && echo "own: none"
if [ "$1" = --print ]; then
  for f in "${own[@]}"; do printf '\n==> %s <==\n' "$f"; cat "$f"; done
fi
exit 0
