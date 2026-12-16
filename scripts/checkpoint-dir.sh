#!/usr/bin/env bash
# harnessoperator-skills — where this session's checkpoints live. /checkpoint, /summary,
# /brief and decision-log.sh all ask here, so they agree with the compact hook.
#
# Usage: checkpoint-dir.sh [dir]   print the folder (and create it, 700)
#
# Without [dir]: the session's pinned folder if it has one ($CLAUDE_CODE_SESSION_ID),
# else keyed from $PWD as below; a git repo is pinned for the session.
# With [dir]: keyed from that folder only; pins are neither read nor written.
#
# Keying: a git repo (or worktree) by its root, so every session on one project shares
# its checkpoints and decisions. A folder that is not a repo says nothing about the
# project: many sessions are opened in the same unrelated folder, and sharing its slug
# mixed their checkpoints, numbered two decisions D20 and showed one session another's
# work in /summary. So outside a repo each session gets its own folder,
# <folder-slug>--session-<first 8 of the id>, unless no session id is known.
# Needs bash; git is optional. Tests: bash tests/test-checkpoint.sh

umask 077   # checkpoints quote the session; owner-only
base="$HOME/.claude/checkpoints"
slug() { printf '%s' "$1" | sed 's#[^A-Za-z0-9]#-#g'; }
s=${CLAUDE_CODE_SESSION_ID//[^A-Za-z0-9_-]/}
pin=; [ -n "$s" ] && [ -z "$1" ] && pin="$base/.sessions/$s"

if [ -n "$pin" ] && [ -f "$pin" ] && d=$(head -1 "$pin") && [ -d "$d" ]; then echo "$d"; exit 0; fi

dir=${1:-$PWD}
[ -d "$dir" ] || { echo "No such folder: $dir" >&2; exit 1; }
if root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  d="$base/$(slug "$root")"
  mkdir -p "$d" || exit 1
  [ -n "$pin" ] && mkdir -p "${pin%/*}" && echo "$d" > "$pin"
else
  # Not pinned: the session may still move into a repo, which then becomes its folder.
  d="$base/$(slug "$(cd "$dir" && pwd -P)")"
  [ -n "$s" ] && d="$d--session-${s:0:8}"
  mkdir -p "$d" || exit 1
fi
echo "$d"
