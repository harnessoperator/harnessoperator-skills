#!/usr/bin/env bash
# harnessoperator-skills — roadmap: checks a project's ROADMAP.md for /roadmap and /upkeep.
# A roadmap goes wrong in two ways: it fills up until it says nothing, or it is written once
# and never read again. Both can be measured, so both are checked here: how much is in Now,
# whether each item says why and when it is done, and how long since anyone looked.
#
# Usage: roadmap.sh check [dir]   findings (FAIL/WARN <id> <text>), then a count; exit 1 on FAIL
#        roadmap.sh path [dir]    the roadmap's path, or where a new one goes
#        roadmap.sh next [dir]    the next free item id (R<n>)
#
# The format, which /roadmap writes:
#   Reviewed: 2026-12-22
#   ## Now          ### R1 — <problem>   with "- why:", "- done when:" and "- since: <date>"
#   ## Next         ### R2 — <problem>   with "- why:"
#   ## Later        - R3 · added <date> · <problem>
#   ## Not doing    - <idea>: <reason> (<date>)   an item that had an id keeps it: - R4 · <idea>: ...
#   ## Shipped      - R0 · <date> · <what changed for the user>
# Read-only. Needs bash and jq. Tests: bash tests/test-upkeep.sh

now_max=${HO_ROADMAP_NOW:-3}
cmd=${1:-check}; dir=$(cd "${2:-.}" 2>/dev/null && pwd -P) || { echo "roadmap: no such folder: $2" >&2; exit 1; }
dir=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || echo "$dir")
# In this order, not in that of ls, which follows the language setting: on a Mac disk both
# spellings are one file, and git knows no history under the wrong one.
f="$dir/ROADMAP.md"
for c in ROADMAP.md docs/ROADMAP.md roadmap.md docs/roadmap.md; do [ -e "$dir/$c" ] && { f="$dir/$c"; break; }; done
# days <date>: days since it; nothing when it is no date.
days() { jq -n --arg d "$1" 'try ((now - ($d + "T00:00:00Z" | fromdateiso8601)) / 86400 | floor) catch empty'; }
fails=0; warns=0
fail() { fails=$((fails + 1)); printf 'FAIL %-22s %s\n' "$1" "$2"; }
warn() { warns=$((warns + 1)); printf 'WARN %-22s %s\n' "$1" "$2"; }

case "$cmd" in
(path) echo "$f"; exit 0 ;;
(next)
  # Ids are never reused: they are in commits and briefs. An item can have left the file since
  # (Shipped keeps five), so the file's history is read too. Only where an item starts: "R2" in a
  # sentence may be a storage service. 10#: R08 is not an octal number.
  m=$({ cat "$f"; git -C "$dir" log -p --format= -- "$f" | sed -n 's/^[-+]//p'; } 2>/dev/null |
    grep -oE '^(###|[-*+]) +\**R[0-9]+' | sed 's/.*R//' | sort -n | tail -1)
  echo "R$((10#${m:-0} + 1))"; exit 0 ;;
(check) ;;
(*) echo "roadmap: unknown command $cmd (check, path, next)" >&2; exit 1 ;;
esac

if [ ! -f "$f" ]; then warn roadmap:missing "no ROADMAP.md: what comes next is only in someone's head"; echo; echo "roadmap: 0 fail, 1 warn"; exit 0; fi
if ! grep -qE '^## Now' "$f" || ! grep -qE '^## Next' "$f" || ! grep -qE '^## Later' "$f"; then
  # A roadmap in another shape is somebody's work, not a mistake. Say so once and judge no further.
  warn roadmap:format "${f#"$dir"/} is not in Now / Next / Later form, so its items cannot be checked"
  echo; echo "roadmap: 0 fail, 1 warn"; exit 0
fi

# One line per item: section|id|why|done when|since or added|title. Written by hand, so "Why:",
# "**why:**", "* why:" and a reason on the next line all count, and so does "## Now:".
items=$(awk '
  function out() { if (id != "") print sec "|" id "|" why "|" don "|" dat "|" ttl; id = ""; key = "" }
  function start(i, t) { out(); id = i; why = don = dat = ""; ttl = t; gsub(/\|/, "/", ttl) }
  function rid(t) { return match(t, /^\**R[0-9]+/) ? substr(t, RSTART, RLENGTH) : "" }
  function put(k, v) { if (k == "why") why = "y"; else if (k == "done when") don = "y"; else if (match(v, /[0-9]+-[0-9]+-[0-9]+/)) dat = substr(v, RSTART, RLENGTH); key = "" }
  { sub(/\r$/, "") }
  /^## / { out(); sec = tolower(substr($0, 4)); gsub(/[^a-z]/, "", sec); next }
  /^### / && (sec == "now" || sec == "next") {
    t = substr($0, 5); i = rid(t); sub(/^\**R[0-9]+[^A-Za-z0-9`"]*/, "", t); gsub(/\*/, "", i); start(i == "" ? "?" : i, t); next }
  /^[-*+] / && (sec == "later" || sec == "shipped" || sec == "notdoing") {
    t = substr($0, 3); i = rid(t); gsub(/\*/, "", i)
    # Only an item in Later needs an id; elsewhere an id counts, so that nobody uses it again.
    start(i != "" ? i : (sec == "later" ? "?" : "-"), t); if (match(t, /added [0-9-]+/)) dat = substr(t, RSTART + 6, RLENGTH - 6)
    out(); next }
  id != "" {
    l = tolower($0); gsub(/[*_][*_]/, "", l)
    if (match(l, /^ *[-*+] +(why|done when|since) *:/)) {
      key = substr(l, RSTART, RLENGTH - 1); gsub(/^ *[-*+] +| +$/, "", key); v = substr(l, RSTART + RLENGTH)
      if (v ~ /[^ \t]/) put(key, v) }
    else if (key != "" && l ~ /[^ \t]/) { if (l ~ /^[ \t]|^[^-*+#]/) put(key, l); else key = "" } }
  END { out() }' "$f")
n() { grep -c "^$1|" <<<"$items"; }

r=$(sed -nE 's/^\**Reviewed:?\** *([0-9]{4}-[0-9]{2}-[0-9]{2}).*/\1/p' "$f" | head -1); d=$(days "$r")
if [ -z "$d" ]; then fail roadmap:reviewed "no \"Reviewed: <YYYY-MM-DD>\" line, so nobody can tell if it still holds"
elif [ "$d" -lt -1 ]; then fail roadmap:reviewed "Reviewed is $r, a day that has not come yet"
elif [ "$d" -gt 45 ]; then warn roadmap:reviewed "last reviewed $d days ago"; fi
c=$(n now); [ "$c" -gt "$now_max" ] && fail roadmap:now "$c items in Now; $now_max at most, or nothing is first"
[ "$c" -eq 0 ] && warn roadmap:now "Now is empty: move one item up, or call the project stable"
c=$(n later); [ "$c" -gt 10 ] && warn roadmap:later "$c items in Later: keep the ten you would argue for today"
dup=$(cut -d'|' -f2 <<<"$items" | grep '^R' | sort | uniq -d | paste -sd ' ' -)
[ -n "$dup" ] && fail roadmap:ids "used twice: $dup"

while IFS='|' read -r sec id why don dat ttl; do
  [ -n "$sec" ] || continue
  [ "$id" = "?" ] && { fail roadmap:ids "no R-number on: ${ttl:0:60}"; continue; }
  case "$sec" in
    (now)
      m=""; [ -n "$why" ] || m="$m why"; [ -n "$don" ] || m="$m done-when"; [ -n "$dat" ] || m="$m since"
      [ -n "$m" ] && fail "roadmap:$id" "in Now without:$m"
      d=$(days "$dat"); [ -z "$dat" ] || { [ -n "$d" ] && [ "$d" -ge -1 ]; } || fail "roadmap:$id" "since is $dat, which is no day in the past"
      [ -n "$d" ] && [ "$d" -gt 60 ] && warn "roadmap:$id" "in Now for $d days: split it, move it back, or drop it" ;;
    (next) [ -n "$why" ] || fail "roadmap:$id" "in Next without: why" ;;
    (later) d=$(days "$dat")
      if [ -z "$d" ] || [ "$d" -lt -1 ]; then warn "roadmap:$id" "in Later with no \"added <date>\" in the past"
      elif [ "$d" -gt 180 ]; then warn "roadmap:$id" "in Later for $d days: argue for it again, or let it go"; fi ;;
  esac
done <<<"$items"
c=$(n shipped)
[ "$c" -gt 5 ] && warn roadmap:shipped "$c items in Shipped: keep the last five, the changelog has the rest"

echo; echo "roadmap: $fails fail, $warns warn · now $(n now), next $(n next), later $(n later)"
[ "$fails" -eq 0 ]
