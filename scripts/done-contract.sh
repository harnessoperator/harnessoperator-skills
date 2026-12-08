#!/usr/bin/env bash
# harnessoperator-skills — done contract: the mechanical half of /define-done, /is-done
# and /done. A definition of done that lives only in the conversation is gone after the
# next compaction, and a second session in the same folder would overwrite a shared
# file. So each session keeps its own contract beside the project's checkpoints, and
# this script owns the parts that must be exact: where the file is, which session it
# belongs to, and which criteria are still open.
#
# Usage:
#   done-contract.sh path [dir]     print this session's contract path (creating its folder, 700)
#   done-contract.sh open [dir]     the open criteria, one line each, then a count per owner
#   done-contract.sh others [dir]   open contracts of other sessions in this project, newest first
# [dir] defaults to $PWD. Keyed like checkpoints: the repo root, or the symlink-free
# folder outside a repo. The session comes from CLAUDE_CODE_SESSION_ID, which Claude Code
# sets in the Bash tool's environment; hooks get the same id as session_id.
# Needs bash; git is optional. Tests: bash tests/test-checkpoint.sh

umask 077   # a contract quotes the session; owner-only like the checkpoints beside it
cmd=$1; dir=${2:-$PWD}
[ -d "$dir" ] || { echo "No such folder: $dir" >&2; exit 1; }
root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || root=$(cd "$dir" && pwd -P)
folder="$HOME/.claude/checkpoints/$(printf '%s' "$root" | sed 's#[^A-Za-z0-9]#-#g')/done"
# The id becomes a file name, so only safe characters survive (same rule as checkpoint.sh).
session=${CLAUDE_CODE_SESSION_ID:-}; session=${session//[^A-Za-z0-9_-]/}
# shortcut: without a session id every session of a day shares one file; upgrade if a
# harness without the variable is used with parallel sessions.
session=${session:-unknown-$(date +%F)}
file="$folder/$session.md"
status() { sed -n 's/^- status: *//p' "$1" | head -1; }

# A criterion is "- [S] C<n> · owner · rung · kind — text" under "## Done means":
# S is a space while open, x when met, - when the user waived it.
case "$cmd" in
  path)
    mkdir -p "$folder" && echo "$file" ;;
  open)
    [ -f "$file" ] || { echo "No done contract for this session ($file)"; exit 0; }
    awk '/^## /{on = ($0 ~ /^## Done means/); next}
         on && /^- \[ \] C[0-9]+/ { print; split($0, p, " · "); o[p[2]]++ }
         END { printf "open: %d agent, %d user, %d external — %s\n", o["agent"], o["user"], o["external"], FILENAME }' "$file" ;;
  others)
    # Archived copies (<session>-<date>.md) are closed by then, so status filters them out.
    ls -t "$folder"/*.md 2>/dev/null | while IFS= read -r f; do
      [ "$f" = "$file" ] && continue
      case "$(status "$f")" in (open|closing|your-move|draft) echo "$f" ;; esac
    done ;;
  *)
    echo "Usage: done-contract.sh path|open|others [dir]" >&2; exit 1 ;;
esac
