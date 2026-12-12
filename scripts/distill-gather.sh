#!/usr/bin/env bash
# harnessoperator-skills — distill gathering: the mechanical half of `/distill`.
# A finished piece of work leaves its experience in places no model can read whole:
# transcripts of tens of megabytes, a dozen checkpoint files, a decision log, memory notes.
# This script finds everything on disk that belongs to the work and boils the transcripts
# down to an evidence pack small enough to read: what the user asked and corrected, which
# commands ran, which files were written (and how often: churn marks the hard parts), which
# tools were used, and what failed. The model then rebuilds the path that worked from it.
#
# Usage: distill-gather.sh <pack-name> <term>...
#   term = a project folder (its sessions are found by working directory),
#          a keyword (matches checkpoint and transcript folder names, and memory notes),
#          a session id or its first 8 characters, or a path to a transcript .jsonl.
# Writes ~/.claude/distill/<pack-name>/evidence/ and prints what it found.
# Reads transcripts and checkpoints; changes nothing outside the pack. Needs bash and jq.
# Tests: bash tests/test-checkpoint.sh

usage() { echo "Usage: distill-gather.sh <pack-name> <folder | keyword | session-id | transcript.jsonl>..." >&2; exit 1; }
[ $# -ge 2 ] || usage
name=$1; shift
case "$name" in (*[!a-z0-9-]*|''|-*) echo "Pack name: lowercase letters, digits and dashes only." >&2; exit 1 ;; esac
command -v jq >/dev/null || { echo "jq is required." >&2; exit 1; }

claude="$HOME/.claude"
pack="$claude/distill/$name"; ev="$pack/evidence"
MAXLEN=${HO_DISTILL_MSG_MAX:-1500}      # one typed message, in characters
MAXERR=${HO_DISTILL_ERR_MAX:-150}       # failed tool calls kept
DAYS=${HO_DISTILL_DAYS:-120}            # how far back a session can be and still be found
slugify() { printf '%s' "$1" | sed 's#[^A-Za-z0-9]#-#g'; }
mtime()   { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }   # GNU, then BSD
day()     { date -r "$1" +%F 2>/dev/null || date -d "@$1" +%F; }

# The pack holds the user's own words and commands: private to them, like the checkpoints.
umask 077
mkdir -p "$ev" || exit 1
tlist=$(mktemp); cplist=$(mktemp); memlist=$(mktemp); projlist=$(mktemp)
trap 'rm -f "$tlist" "$cplist" "$memlist" "$projlist"' EXIT

# --- 1. Find the sources -----------------------------------------------------------
# Top-level transcripts only: a subagent's transcript holds the orchestrator's words.
# Checkpoint folders hold hardlinks of the live transcripts, so one per inode is enough,
# and that halves what the working-directory search below has to read.
all_transcripts() {
  find "$claude/projects" "$claude/checkpoints" -maxdepth 2 -name '*.jsonl' -mtime -"$DAYS" -exec ls -i {} + 2>/dev/null |
    awk '!seen[$1]++ { sub(/^ *[0-9]+ /, ""); print }'
}

# Which of the files named on stdin contain the text. Every transcript on the machine is
# searched, which can be gigabytes: ripgrep does that in seconds, grep in minutes.
with_text() {
  if command -v rg >/dev/null 2>&1; then tr '\n' '\0' | xargs -0 rg -lF -- "$1" 2>/dev/null
  else while IFS= read -r f; do LC_ALL=C grep -qF -m1 -- "$1" "$f" 2>/dev/null && printf '%s\n' "$f"; done; fi
}

for term in "$@"; do
  if [ -f "$term" ]; then
    printf '%s\n' "$term" >> "$tlist"
  elif [ -d "$term" ]; then
    p=$(cd "$term" && pwd -P); printf '%s\n' "$p" >> "$projlist"
    s=$(slugify "$p")
    # Folders named after the project, and after anything inside it (worktrees, subfolders).
    ls -d "$claude/checkpoints/$s"* 2>/dev/null >> "$cplist"
    find "$claude/projects" -maxdepth 1 -name "$s*" 2>/dev/null | while IFS= read -r d; do
      find "$d" -maxdepth 1 -name '*.jsonl'; done >> "$tlist"
    # A session started in a parent folder is filed under the parent, so its folder name
    # says nothing. Every entry records the working directory, and that does.
    all_transcripts | with_text "\"cwd\":\"$p" >> "$tlist"
    grep -rlF "$p" "$claude"/projects/*/memory 2>/dev/null >> "$memlist"
  else
    hit=0
    # A session id, whole or its first characters.
    if printf '%s' "$term" | grep -qE '^[0-9a-f]{8}[0-9a-f-]*$'; then
      all_transcripts | grep -F "/$term" >> "$tlist" && hit=1
    fi
    if [ $hit = 0 ]; then
      ls -d "$claude"/checkpoints/*/ 2>/dev/null | grep -i -- "$term" | sed 's#/$##' >> "$cplist"
      ls -d "$claude"/projects/*/ 2>/dev/null | grep -i -- "$term" | while IFS= read -r d; do
        find "${d%/}" -maxdepth 1 -name '*.jsonl'; done >> "$tlist"
      grep -rli -- "$term" "$claude"/projects/*/memory 2>/dev/null >> "$memlist"
    fi
  fi
done
# Checkpoint folders keep a hardlinked copy of each transcript: read those too.
while IFS= read -r d; do find "$d" -maxdepth 1 -name '*.jsonl' 2>/dev/null; done < "$cplist" >> "$tlist"

# One file per session: the checkpoint copy is a hardlink of the live transcript, and
# `<id>.transcript.jsonl` and `<id>.jsonl` are the same session. Keep the bigger one.
transcripts=$(sort -u "$tlist" | while IFS= read -r f; do
    [ -s "$f" ] || continue
    id=$(basename "$f" | sed 's/\.transcript\.jsonl$//; s/\.jsonl$//')
    printf '%s\t%s\t%s\n' "$id" "$(wc -c < "$f" | tr -d ' ')" "$f"
  done | sort -t "$(printf '\t')" -k1,1 -k2,2nr | awk -F'\t' '!seen[$1]++ {print $3}')

# --- 2. Boil the transcripts down ----------------------------------------------------
# Secrets get typed into commands and echoed in errors. Blank the common shapes before
# anything is written. shortcut: pattern-based, so an unusual secret can still get through;
# /distill tells the model never to copy a value it finds, and distill-check.sh scans the
# finished skill again.
redact() {
  sed -E \
    -e 's/(sk|pk|rk)-[A-Za-z0-9_-]{16,}/[REDACTED]/g' \
    -e 's/(ghp|gho|ghs|ghu|github_pat)_[A-Za-z0-9_]{16,}/[REDACTED]/g' \
    -e 's/(xox[a-z]-|AKIA|AIza)[A-Za-z0-9_-]{12,}/[REDACTED]/g' \
    -e 's/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{6,}/[REDACTED]/g' \
    -e 's/([Bb]earer|[Bb]asic) +[A-Za-z0-9._~+\/=-]{12,}/\1 [REDACTED]/g' \
    -e 's/(([A-Za-z0-9_]*)(KEY|TOKEN|SECRET|PASSWORD|PASSWD|PASS|PWD)[A-Za-z0-9_]*["'"'"']?[=:] *["'"'"']?)[^ "'"'"'&;⏎]{6,}/\1[REDACTED]/g' \
    -e 's#(://[^/:@ ]+:)[^@/ ]+@#\1[REDACTED]@#g'
}

# One pass per transcript gives every kind of line, tagged in the first column:
#   A  a message the user typed          C  a shell command the agent ran
#   F  a file the agent wrote or edited  T  a tool, skill or subagent it used
#   E  a tool call that failed, with what was called
# "Typed" follows lesson-mine.sh: no tool results, harness notes, compact summaries,
# injected tags or messages whose origin is not a human.
program='
def text: if type == "string" then . else (map(select(.type? == "text") | .text) | join(" ")) end;
def flat: gsub("[\r\n\t]+"; " ⏎ ");
def short($n): flat | if length > $n then .[0:$n] + " …[cut]" else . end;
def call: if .name == "Bash" then (.input.command // "") else (.input | tostring) end;
[inputs | fromjson? | select(.isSidechain != true)] as $e
| ($e | map(select(.type == "assistant") | .message.content[]? | select(.type? == "tool_use")
             | {key: .id, value: {n: .name, c: (call | short(300))}}) | from_entries) as $calls
| $e[]
| (.timestamp // "")[0:16] as $ts | (.sessionId // "")[0:8] as $s
| if .type == "user" and (.isMeta != true) and (.isCompactSummary != true)
     and ((.origin.kind // "human") == "human") and ((.message.content | type) == "string"
          or ((.message.content // []) | map(.type? == "tool_result") | any | not)) then
    ((.message.content // "") | text) as $u
    | select(($u | length) > 1 and ($u | test("^\\s*(<|Caveat:|Stop hook feedback|This session is being continued)"; "i") | not))
    | ["A", $ts, $s, ($u | short($max))]
  elif .type == "user" and ((.message.content | type) == "array") then
    .message.content[] | select(.type? == "tool_result" and .is_error == true)
    | ($calls[.tool_use_id] // {n: "?", c: ""}) as $c
    | ["E", $ts, $s, $c.n, $c.c, ((.content // "") | text | short(400)), .tool_use_id]
  elif .type == "assistant" then
    .message.content[]? | select(.type? == "tool_use")
    | (if .name == "Bash" then ["C", $ts, $s, ((.input.command // "") | short(400)), .id]
       elif (.name | test("^(Write|Edit|MultiEdit|NotebookEdit)$")) then ["F", $ts, $s, .name, (.input.file_path // .input.notebook_path // ""), .id]
       else empty end),
      ["T", $ts, $s, (if .name == "Skill" then "Skill:" + (.input.skill // "?")
                      elif .name == "Agent" or .name == "Task" then "Agent:" + (.input.subagent_type // "general") + (if .input.model then "/" + .input.model else "" end)
                      else .name end), .id]
  else empty end
| @tsv
'
raw=$(mktemp); trap 'rm -f "$tlist" "$cplist" "$memlist" "$projlist" "$raw"' EXIT
nt=0
printf '%s\n' "$transcripts" | while IFS= read -r f; do
  [ -n "$f" ] && jq -Rnr --argjson max "$MAXLEN" "$program" "$f" 2>/dev/null
done | redact |
  # A forked or resumed session copies earlier entries into its own file: keep one of each.
  # Tool lines end with the call's id, so two identical calls in one minute stay two.
  awk '!seen[$0]++' | sort -t "$(printf '\t')" -k2,2 -s > "$raw"
nt=$(printf '%s\n' "$transcripts" | grep -c .)

tab=$(printf '\t')
# asks.md: the spine. The goal, every change of direction, every correction and approval.
{ echo "# What the user typed, oldest first ($name)"; echo
  awk -F'\t' '$1=="A" {printf "## %s · %s\n%s\n\n", $2, $3, $4}' "$raw" | sed 's/ ⏎ /\
/g'; } > "$ev/asks.md"
# commands.tsv: times run, first run, last run, the command. Oldest first.
{ printf 'runs\tfirst\tlast\tcommand\n'
  awk -F'\t' '$1=="C" { if (!($4 in n)) { order[++k]=$4; first[$4]=$2 } n[$4]++; last[$4]=$2 }
    END { for (i=1;i<=k;i++) { c=order[i]; printf "%d\t%s\t%s\t%s\n", n[c], first[c], last[c], c } }' "$raw"
} > "$ev/commands.tsv"
# files.tsv: most rewritten first. A file touched twenty times is where the work was hard;
# a script written once and run often is tooling worth keeping.
{ printf 'writes\tfirst\tlast\texists\tfile\n'
  awk -F'\t' '$1=="F" && $5!="" { if (!($5 in n)) first[$5]=$2; n[$5]++; last[$5]=$2 }
    END { for (f in n) printf "%d\t%s\t%s\t%s\n", n[f], first[f], last[f], f }' "$raw" |
  sort -t "$tab" -k1,1nr -k2,2 | while IFS="$tab" read -r n a b f; do
    [ -e "$f" ] && x=yes || x=gone
    printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$a" "$b" "$x" "$f"; done
} > "$ev/files.tsv"
{ printf 'uses\tfirst\ttool\n'
  awk -F'\t' '$1=="T" { if (!($4 in n)) first[$4]=$2; n[$4]++ } END { for (t in n) printf "%d\t%s\t%s\n", n[t], first[t], t }' "$raw" |
  sort -t "$tab" -k1,1nr
} > "$ev/tools.tsv"
# errors.md: the dead ends. What was tried, and what came back.
{ echo "# Tool calls that failed, oldest first ($name)"; echo
  awk -F'\t' -v max="$MAXERR" '$1=="E" { if (++k <= max) printf "## %s · %s · %s\nCALL: %s\nGOT:  %s\n\n", $2, $3, $4, $5, $6 }
    END { if (k > max) printf "(%d more not shown; raise HO_DISTILL_ERR_MAX)\n", k - max }' "$raw"
} > "$ev/errors.md"

# --- 3. The index: where everything is -----------------------------------------------
count() { awk -F'\t' -v k="$1" '$1==k' "$raw" | grep -c .; }
{
  echo "# Sources for '$name'"
  echo "Gathered $(date '+%F %H:%M') from: $*"
  echo
  echo "## Transcripts ($nt sessions)"
  echo "Never read one whole. Search it: \`grep -o '.\\{200\\}<word>.\\{200\\}' <file> | head\`."
  printf '%s\n' "$transcripts" | while IFS= read -r f; do
    [ -n "$f" ] && echo "- $f ($(( $(wc -c < "$f") / 1024 )) KB, last written $(day "$(mtime "$f")"))"; done
  echo
  echo "## Checkpoints, briefs and decisions"
  echo "Structured and verified when written: read these first. CHECKPOINT.md is the newest;"
  echo "the dated ones show how the work moved."
  sort -u "$cplist" | while IFS= read -r d; do
    [ -d "$d" ] || continue
    find "$d" -maxdepth 2 -name '*.md' 2>/dev/null | sort | while IFS= read -r f; do
      echo "- $f ($(day "$(mtime "$f")"))"; done; done
  echo
  echo "## Memory notes that mention it"
  sort -u "$memlist" | sed 's/^/- /'
  echo
  echo "## Project folders"
  echo "What is on disk now is the truth about what was built; the transcript says why."
  sort -u "$projlist" | while IFS= read -r p; do
    echo "- $p"
    find "$p" -maxdepth 2 \( -name node_modules -o -name .git \) -prune -o -type f \
      \( -name 'CLAUDE.md' -o -name 'README*' -o -name 'PRODUCT.md' -o -name 'DESIGN.md' -o -name '*.sh' -o -name 'Makefile' -o -name 'package.json' \) -print 2>/dev/null |
      sort | head -40 | sed 's/^/  - /'
    [ -d "$p/.git" ] && echo "  - git: $(git -C "$p" rev-list --count HEAD 2>/dev/null) commits (\`git -C \"$p\" log --oneline --reverse\` is the order things were built in)"
  done
  echo
  echo "## Evidence pack ($ev)"
  echo "- asks.md: $(count A) typed messages"
  echo "- commands.tsv: $(count C) shell commands run, $(($(wc -l < "$ev/commands.tsv") - 1)) distinct"
  echo "- files.tsv: $(($(wc -l < "$ev/files.tsv") - 1)) files written or edited, most rewritten first"
  echo "- tools.tsv: tools, skills and subagents used"
  echo "- errors.md: $(count E) failed tool calls (first $MAXERR kept)"
} > "$ev/sources.md"

cat "$ev/sources.md"
[ "$nt" -gt 0 ] || echo "
No transcripts matched. Pass the project folder, a session id, or a transcript path."
exit 0
