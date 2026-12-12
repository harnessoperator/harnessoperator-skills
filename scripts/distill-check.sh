#!/usr/bin/env bash
# harnessoperator-skills — distill check: is a distilled skill fit to run from cold?
# A skill written at the end of a long session reads fine to the session that wrote it and
# fails the next one: it points at files that were never copied in, its scripts still
# carry the first customer's name, or a key got pasted into an example. This script checks
# the things a machine can check, so `/distill` spends its cold read on the rest.
#
# Usage: distill-check.sh <skill-folder> [--forbid <word>]...
#   --forbid  a value that belonged to the source run only (a business name, a domain).
#             Finding it outside PROVENANCE.md and examples/ means the skill was not
#             generalized: the next run would inherit the last one's customer.
# Prints one line per finding (FAIL, WARN, ok); exits 1 if anything failed.
# Read-only. Needs bash. Tests: bash tests/test-checkpoint.sh

dir=${1:-}; [ -n "$dir" ] && shift
[ -d "$dir" ] || { echo "Usage: distill-check.sh <skill-folder> [--forbid <word>]..." >&2; exit 1; }
forbid=$(mktemp); trap 'rm -f "$forbid"' EXIT
while [ $# -gt 0 ]; do
  case "$1" in
    (--forbid) [ -n "${2:-}" ] && printf '%s\n' "$2" >> "$forbid"; shift 2 || break ;;
    (*) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

dir=${dir%/}; skill="$dir/SKILL.md"; fails=0; warns=0
fail() { fails=$((fails+1)); echo "FAIL  $*"; }
warn() { warns=$((warns+1)); echo "WARN  $*"; }
ok()   { echo "ok    $*"; }
# Text files of the package. Binary assets can't leak a path or be read by a model.
texts() { find "$dir" -type f ! -name '.DS_Store' ! -path '*/.git/*' -exec grep -Il . {} + 2>/dev/null; }

# --- 1. The skill file itself ----------------------------------------------------------
if [ ! -f "$skill" ]; then fail "SKILL.md is missing"; echo; echo "1 failed"; exit 1; fi
front=$(awk 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit} NR>1 {print}' "$skill")
fname=$(printf '%s\n' "$front" | sed -n 's/^name: *//p' | head -1)
fdesc=$(printf '%s\n' "$front" | sed -n 's/^description: *//p' | head -1)
if [ -z "$fname" ]; then fail "SKILL.md: no 'name:' in the front matter"
elif [ "$fname" != "$(basename "$dir")" ]; then fail "SKILL.md: name '$fname' is not the folder name '$(basename "$dir")'"
else ok "name matches the folder: $fname"; fi
# The description is all a future session sees when it decides whether to load the skill.
if [ -z "$fdesc" ]; then fail "SKILL.md: no 'description:' in the front matter"
elif [ ${#fdesc} -lt 80 ]; then warn "SKILL.md: description is ${#fdesc} characters; say what it makes and when to use it"
elif [ ${#fdesc} -gt 1024 ]; then fail "SKILL.md: description is ${#fdesc} characters (limit 1024)"
else ok "description: ${#fdesc} characters"; fi
lines=$(wc -l < "$skill" | tr -d ' ')
[ "$lines" -le 300 ] && ok "SKILL.md: $lines lines" || warn "SKILL.md: $lines lines; move stage detail into references/ so it loads only when needed"
for h in "Inputs" "Stages" "Human gates"; do
  grep -qiE "^#+ .*$h" "$skill" && ok "section: $h" || fail "SKILL.md: no '$h' section"
done
[ -f "$dir/PROVENANCE.md" ] && ok "PROVENANCE.md" || fail "PROVENANCE.md is missing: nobody can tell what this skill rests on"
grep -rqiE '^#+ .*(gotcha|dead end)' "$dir" --include='*.md' 2>/dev/null && ok "gotchas are written down" ||
  warn "no gotchas or dead ends anywhere: the failed tries are the experience worth keeping"

# --- 2. Every file it names exists, and every file it ships is named ---------------------
refs=$(texts | grep '\.md$' | while IFS= read -r f; do
  grep -oE '(references|scripts|templates|examples)/[A-Za-z0-9._/-]+' "$f" 2>/dev/null; done | sed 's/[.,;:)]*$//' | sort -u)
missing=0
for r in $refs; do
  # A name ending in "/" is the folder; one with a placeholder (<n>, *) names a pattern.
  case "$r" in (*/|*'*'*|*'<'*) continue ;; esac
  [ -e "$dir/$r" ] || { fail "names $r, which is not in the package"; missing=1; }
done
[ $missing = 0 ] && ok "every file the skill names exists"
find "$dir/references" "$dir/scripts" "$dir/templates" -maxdepth 1 -type f ! -name '.DS_Store' 2>/dev/null | while IFS= read -r f; do
  rel=${f#"$dir"/}
  printf '%s\n' "$refs" | grep -qxF "$rel" || echo "WARN  $rel is shipped but nothing tells the reader when to open it"
done
warns=$((warns + $(find "$dir/references" "$dir/scripts" "$dir/templates" -maxdepth 1 -type f ! -name '.DS_Store' 2>/dev/null | while IFS= read -r f; do
  printf '%s\n' "$refs" | grep -qxF "${f#"$dir"/}" || echo x; done | grep -c x)))

# --- 3. Scripts run at all --------------------------------------------------------------
find "$dir" -type f -name '*.sh' ! -path '*/.git/*' 2>/dev/null | while IFS= read -r f; do
  bash -n "$f" 2>/dev/null || echo "FAIL  ${f#"$dir"/}: bash -n finds a syntax error"
  [ -x "$f" ] || echo "FAIL  ${f#"$dir"/}: not executable"
done > "$forbid.sh"
cat "$forbid.sh"; fails=$((fails + $(grep -c '^FAIL' "$forbid.sh"))); rm -f "$forbid.sh"
n=$(find "$dir" -type f -name '*.sh' ! -path '*/.git/*' 2>/dev/null | grep -c .)
[ "$n" -gt 0 ] && ok "$n shell scripts checked with bash -n" || warn "no scripts: is none of the work repeatable by a command?"

# --- 4. Nothing secret, nothing that belongs to one machine or one customer --------------
# The value is never printed: only where it is.
secret='(sk|pk|rk)-[A-Za-z0-9_-]{20,}|(ghp|gho|ghs|ghu|github_pat)_[A-Za-z0-9_]{20,}|xox[a-z]-[A-Za-z0-9-]{12,}|AKIA[A-Z0-9]{12,}|AIza[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.|-----BEGIN [A-Z ]*PRIVATE KEY|[Bb]earer +[A-Za-z0-9._~+/=-]{20,}|://[^/:@ ]+:[^@/ $<{]{6,}@'
hits=$(texts | while IFS= read -r f; do grep -nE -- "$secret" "$f" 2>/dev/null | cut -d: -f1 | sed "s#^#${f#"$dir"/}:#"; done)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits" | while IFS= read -r h; do echo "FAIL  $h looks like a secret value; name the variable instead"; done
  fails=$((fails + $(printf '%s\n' "$hits" | grep -c .)))
else ok "no secret-shaped values"; fi

# A home folder path works on one machine. PROVENANCE.md may say where the work was done.
hits=$(texts | grep -v '/PROVENANCE\.md$' | while IFS= read -r f; do
  grep -nE '(/Users/|/home/)[A-Za-z0-9._-]+/|/Volumes/[A-Za-z0-9._-]+/' "$f" 2>/dev/null | cut -d: -f1 | sed "s#^#${f#"$dir"/}:#"; done)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits" | head -20 | while IFS= read -r h; do echo "WARN  $h has a path from one machine; use an input, \$HOME or a path relative to the run folder"; done
  warns=$((warns + $(printf '%s\n' "$hits" | grep -c .)))
else ok "no machine-specific paths"; fi

while IFS= read -r w; do
  [ -n "$w" ] || continue
  hits=$(texts | grep -vE '/PROVENANCE\.md$|/examples/' | while IFS= read -r f; do
    grep -niF -- "$w" "$f" 2>/dev/null | cut -d: -f1 | sed "s#^#${f#"$dir"/}:#"; done)
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits" | head -20 | while IFS= read -r h; do echo "FAIL  $h still says '$w': a value of the source run, not of the next one"; done
    fails=$((fails + $(printf '%s\n' "$hits" | grep -c .)))
  else ok "'$w' appears only in PROVENANCE.md and examples/"; fi
done < "$forbid"

echo
echo "$fails failed, $warns warnings"
[ "$fails" -eq 0 ]
