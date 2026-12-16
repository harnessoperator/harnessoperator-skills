#!/usr/bin/env bash
# harnessoperator-skills — decision log: the mechanical half of /decision.
# A settled choice that lives only in one session's summary gets argued again in the
# next. DECISIONS.md keeps them per project, beside the checkpoints, append-only: an entry
# is never rewritten, only marked superseded by a later one. This script owns the parts
# that must be exact: where the file is, which IDs exist, and what is still in force.
#
# Usage:
#   decision-log.sh path [dir]   print the DECISIONS.md path (creating its folder, 700)
#   decision-log.sh list [dir]   the active decisions, one line each, then a count
#   decision-log.sh next [dir]   the next free ID, e.g. D4 (reserves nothing; use add)
#   decision-log.sh add [dir]    append the entry on stdin, numbering it under a lock;
#                                its heading reads "## D? — <date> — <title>"; prints
#                                "D<n> <file>"
#   decision-log.sh check [dir]  list IDs used more than once; exit 1 if any
# Without [dir], the folder is this session's checkpoint folder (checkpoint-dir.sh: its
# pin, else the repo root, else a per-session folder outside a repo). With [dir], the
# folder is keyed from it alone. Needs bash; git is optional.
# Tests: bash tests/test-checkpoint.sh

umask 077   # decisions quote the session; owner-only like the checkpoints beside them
cmd=$1; shift
folder=$(bash "$(dirname "$0")/checkpoint-dir.sh" "$@") || exit 1
file="$folder/DECISIONS.md"
dups() { [ -f "$file" ] && grep -oE '^## D[0-9]+' "$file" | sort | uniq -d | sed 's/^## //' | paste -sd ' ' -; }
nextid() { n=$( [ -f "$file" ] && grep -oE '^## D[0-9]+' "$file" | tr -dc '0-9\n' | sort -n | tail -1); echo "D$(( ${n:-0} + 1 ))"; }

# Entries are "## D<n> — <date> — <title>" headings, each with a "- **Status:**" line.
case "$cmd" in
  path)
    echo "$file" ;;
  next)
    nextid ;;
  add)
    entry=$(cat)
    grep -q '^## D? ' <<<"$entry" || { echo "The entry needs a '## D? — <date> — <title>' heading" >&2; exit 1; }
    # Two sessions logging at once both read the same highest ID and wrote D20 twice.
    # mkdir is atomic on every filesystem (macOS has no flock); a lock older than a
    # minute is left from a killed run and is taken over.
    lock="$file.lock"
    for _ in $(seq 100); do
      mkdir "$lock" 2>/dev/null && break
      [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$lock" 2>/dev/null
      sleep 0.1
    done
    [ -d "$lock" ] || { echo "Could not lock $file" >&2; exit 1; }
    trap 'rmdir "$lock" 2>/dev/null' EXIT
    id=$(nextid)
    if [ ! -s "$file" ]; then
      printf '# Decisions — %s\nSettled choices, newest last. Read before reopening one; change one only with a new entry that supersedes it.\n' \
        "$(basename "$folder")" > "$file"
    fi
    { echo; awk -v id="$id" '!d && /^## D\? / { sub(/^## D\? /, "## " id " "); d = 1 } 1' <<<"$entry"; } >> "$file"
    echo "$id $file" ;;
  check)
    d=$(dups); [ -z "$d" ] && { echo "No duplicate IDs in $file"; exit 0; }
    echo "Duplicate decision IDs in $file: $d — give the later entry the next free ID and fix any 'Supersedes' that meant it."; exit 1 ;;
  list)
    [ -f "$file" ] || { echo "No decisions logged yet ($file)"; exit 0; }
    awk '
      /^## D[0-9]+/ { if (h != "") out(); h = substr($0, 4); s = "active"; next }
      /^- \*\*Status:\*\*/ { s = tolower($0); sub(/^- \*\*status:\*\* */, "", s) }
      END { if (h != "") out(); printf "%d active, %d superseded — %s\n", a, x, FILENAME }
      function out() { if (s ~ /^superseded/) x++; else { a++; print "- " h } }' "$file"
    d=$(dups); [ -n "$d" ] && echo "WARNING: duplicate IDs $d — run: decision-log.sh check" ;;
  *)
    echo "Usage: decision-log.sh path|list|next|add|check [dir]" >&2; exit 1 ;;
esac
