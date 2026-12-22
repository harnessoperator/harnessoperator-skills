#!/usr/bin/env bash
# Black-box tests for hooks/checkpoint.sh, install.sh, uninstall.sh and the prompts.
# Everything runs with HOME pointed at a temp dir, so your real ~/.claude is never touched.
# Usage: bash tests/test-checkpoint.sh   (exit 0 = all pass). Needs bash, jq, git.

REPO=$(cd "$(dirname "$0")/.." && pwd)
unset CLAUDE_CODE_SESSION_ID   # set inside a Claude session; tests pass it explicitly
HOOK="$REPO/hooks/checkpoint.sh"
CMDS="$REPO/commands"
SH=${SH:-bash}   # SH=/bin/bash runs everything under macOS's stock bash 3.2
pass=0; fail=0
ok()   { pass=$((pass+1)); echo "PASS  $1"; }
bad()  { fail=$((fail+1)); echo "FAIL  $1${2:+ — $2}"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1" "$3"; fi; }
perm() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }   # GNU, then BSD
inode(){ ls -i "$1" | awk '{print $1}'; }

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
run() { HOME="$sandbox" "$SH" "$HOOK"; }   # stdin = JSON payload
ev()  { jq -nc --arg e "$1" --arg s "$2" --arg c "$cwd" '{hook_event_name:$e,source:"compact",session_id:$s,cwd:$c}'; }
ctx() { jq -r .hookSpecificOutput.additionalContext <<<"$1"; }

# A repo, so sessions share its folder; spaces + dots exercise the slug rule.
cwd="$sandbox/Test Dir/my.project"; mkdir -p "$cwd"; git -C "$cwd" init -q
slug=$(git -C "$cwd" rev-parse --show-toplevel | sed 's#[^A-Za-z0-9]#-#g')
dir="$sandbox/.claude/checkpoints/$slug"
transcript="$sandbox/transcript.jsonl"
printf '{"type":"user","message":"hello"}\n' > "$transcript"
post() { jq -nc --arg c "$cwd" --arg s "$1" --arg m "$2" '{hook_event_name:"PostCompact",trigger:"auto",session_id:$s,cwd:$c,compact_summary:$m}' | run; }

# --- basics -------------------------------------------------------------------
for f in "$HOOK" "$REPO/install.sh" "$REPO/uninstall.sh"; do
  check "$(basename "$f"): executable" '[ -x "$f" ]'
  check "$(basename "$f"): bash -n syntax" 'bash -n "$f"'
done

# --- no junk folders, silent start ------------------------------------------
out=$(ev SessionStart s1 | run); rc=$?
check "SessionStart w/o checkpoint: rc=0, no output" '[ $rc -eq 0 ] && [ -z "$out" ]'
echo '{"hook_event_name":"Stop","cwd":"/junk/a"}' | run; echo 'not json' | run 2>/dev/null; rc=$?
check "garbage stdin: rc=0 (never blocks compaction)" '[ $rc -eq 0 ]'
check "unknown event / garbage / SessionStart create no junk folders (a repo start pins its own)" '[ -z "$(ls "$sandbox/.claude/checkpoints" 2>/dev/null | grep -vxF -- "$slug")" ] && [ -z "$(ls -A "$sandbox/.claude/checkpoints/$slug" 2>/dev/null)" ]'

# --- PreCompact: one hardlinked transcript per session ------------------------
for i in 1 2; do
  printf '{"n":%d}\n' $i >> "$transcript"
  jq -nc --arg c "$cwd" --arg t "$transcript" '{hook_event_name:"PreCompact",session_id:"s1",cwd:$c,transcript_path:$t}' | run
done
check "PreCompact: transcript saved as <session>.transcript.jsonl" '[ -f "$dir/s1.transcript.jsonl" ]'
check "PreCompact: two compacts -> still one file per session" '[ $(ls "$dir"/*.transcript.jsonl | wc -l) -eq 1 ]'
check "PreCompact: hardlink, no extra disk (same inode)" '[ "$(inode "$transcript")" = "$(inode "$dir/s1.transcript.jsonl")" ]'
check "PreCompact: content identical" 'cmp -s "$transcript" "$dir/s1.transcript.jsonl"'
jq -nc --arg c "$cwd" '{hook_event_name:"PreCompact",session_id:"s2",cwd:$c,transcript_path:"/nonexistent.jsonl"}' | run; rc=$?
check "PreCompact missing transcript: rc=0" '[ $rc -eq 0 ]'
jq -nc --arg c "$cwd" --arg t "$transcript" '{hook_event_name:"PreCompact",session_id:"../../evil",cwd:$c,transcript_path:$t}' | run
check "PreCompact: session id cannot escape the folder (../)" '[ -f "$dir/evil.transcript.jsonl" ] && [ ! -e "$sandbox/.claude/evil.transcript.jsonl" ]'
rm -f "$dir/evil.transcript.jsonl"

# --- PostCompact --------------------------------------------------------------
summary=$'<analysis>\nSCRATCH thoughts\n</analysis>\n\n<summary>\n## Goal\nline with "quotes", $dollar and `ticks`\n</summary>'
post s1 "$summary"; rc=$?
dated=$(ls -t "$dir"/*_s1.md | head -1)
check "PostCompact: rc=0, latest.md written" '[ $rc -eq 0 ] && [ -f "$dir/latest.md" ]'
check "PostCompact: special chars survive verbatim" 'grep -qF "line with \"quotes\", \$dollar and \`ticks\`" "$dir/latest.md"'
check "PostCompact: <analysis> stripped from latest.md" '! grep -q SCRATCH "$dir/latest.md"'
check "PostCompact: <analysis> kept in dated file" 'grep -q SCRATCH "$dated"'
check "PostCompact: trigger recorded in header" 'grep -q "trigger: auto" "$dir/latest.md"'
sleep 1
jq -nc --arg c "$cwd" '{hook_event_name:"PostCompact",session_id:"s3",cwd:$c,weird_field:"x"}' | run >/dev/null
check "PostCompact no summary: marked EMPTY, keys listed" 'grep -q "EMPTY SUMMARY" "$dir/latest.md" && grep -q weird_field "$dir/latest.md"'

# --- SessionStart is session-aware --------------------------------------------
# s3 compacted last (latest.md is s3's); s1 must still be pointed at its own file.
out=$(ev SessionStart s1 | run)
check "SessionStart: emits valid JSON, hookEventName=SessionStart" '[ "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)" = SessionStart ]'
check "SessionStart: two sessions -> points at OWN checkpoint" 'ctx "$out" | grep -qF "$dated"'
check "SessionStart: points at own transcript" 'ctx "$out" | grep -qF "$dir/s1.transcript.jsonl"'
check "SessionStart: no CHECKPOINT.md -> not mentioned" '! ctx "$out" | grep -q "CHECKPOINT.md"'
echo "# manual" > "$dir/CHECKPOINT.md"
out=$(ev SessionStart s1 | run)
check "SessionStart: manual CHECKPOINT.md mentioned" 'ctx "$out" | grep -qF "$dir/CHECKPOINT.md"'
rm "$dir"/*.md; echo "# manual" > "$dir/CHECKPOINT.md"
out=$(ev SessionStart s9 | run)
check "SessionStart: only CHECKPOINT.md -> still not silent" 'ctx "$out" | grep -qF "CHECKPOINT.md"'

# --- cwd fallback -------------------------------------------------------------
( cd "$sandbox" && jq -nc '{hook_event_name:"PostCompact",session_id:"s4",compact_summary:"x"}' | HOME="$sandbox" "$SH" "$HOOK" >/dev/null )
pslug=$(printf '%s' "$(cd "$sandbox" && pwd -P)" | sed 's#[^A-Za-z0-9]#-#g')
check "missing cwd in payload: falls back to PWD (not a repo: its own session folder)" '[ -f "$sandbox/.claude/checkpoints/$pslug--session-s4/latest.md" ]'

# --- repo subfolder keys by repo root -----------------------------------------
repo="$sandbox/repo"; mkdir -p "$repo/sub/deep"; git -C "$repo" init -q
rroot=$(git -C "$repo" rev-parse --show-toplevel)   # resolves symlinked temp dirs like the hook
rslug=$(printf '%s' "$rroot" | sed 's#[^A-Za-z0-9]#-#g')
jq -nc --arg c "$repo/sub/deep" '{hook_event_name:"PostCompact",session_id:"s5",cwd:$c,compact_summary:"x"}' | run >/dev/null
check "cwd in repo subfolder: checkpoint lands in repo-root folder" '[ -f "$sandbox/.claude/checkpoints/$rslug/latest.md" ]'
check "cwd in repo subfolder: no subfolder-slug folder" '! find "$sandbox/.claude/checkpoints" -maxdepth 1 -name "*-sub-deep" | grep -q .'

# --- umbrella folder: checkpoints go to the project the session worked on ---------
# A non-repo folder holding several projects. The transcript touches beta most (one of
# them a repo), alpha once, and a loose file at the top that must never win.
umb=$(cd "$sandbox" && pwd)/umbrella; mkdir -p "$umb/alpha" "$umb/beta/src"; git -C "$umb/beta" init -q
: > "$umb/notes.md"
broot=$(git -C "$umb/beta" rev-parse --show-toplevel); bslug=$(printf '%s' "$broot" | sed 's#[^A-Za-z0-9]#-#g')
uslug=$(printf '%s' "$(cd "$umb" && pwd -P)" | sed 's#[^A-Za-z0-9]#-#g')
ut="$sandbox/umbrella.jsonl"
{ for f in notes.md notes.md notes.md notes.md; do jq -nc --arg p "$umb/$f" '{type:"assistant",cwd:"/elsewhere",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'; done
  jq -nc --arg p "$umb/alpha/a.js" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'
  jq -nc --arg c "$umb/beta/src" '{type:"user",cwd:$c,message:{content:"hi"}}'
  jq -nc --arg p "$umb/beta/src/b.js" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'
  echo 'not json'; } > "$ut"
uev() { jq -nc --arg e "$1" --arg s "$2" --arg c "$umb" --arg t "$3" --arg m "$full_u" '{hook_event_name:$e,source:"compact",session_id:$s,cwd:$c,transcript_path:$t,compact_summary:$m}'; }
full_u=$'In progress\nNot started\nState of the world\nResume here'
uev PreCompact u1 "$ut" | run; uev PostCompact u1 "$ut" | run >/dev/null
check "umbrella: transcript saved under busiest project (repo root)" '[ -f "$sandbox/.claude/checkpoints/$bslug/u1.transcript.jsonl" ]'
check "umbrella: summary saved beside it, not in umbrella folder" '[ -f "$sandbox/.claude/checkpoints/$bslug/latest.md" ] && [ ! -d "$sandbox/.claude/checkpoints/$uslug" ]'
out=$(uev SessionStart u1 "$ut" | run)
check "umbrella: compact SessionStart finds own checkpoint in project folder" 'ctx "$out" | grep -qF -- "$bslug/" && ctx "$out" | grep -qF "u1.transcript.jsonl"'
check "compact SessionStart: no brief, no brief line" '! ctx "$out" | grep -qF "BRIEF.md"'
printf '# Brief\n' > "$sandbox/.claude/checkpoints/$bslug/BRIEF.md"; out=$(uev SessionStart u1 "$ut" | run)
check "compact SessionStart: names the project's /brief file with its age" 'ctx "$out" | grep -qF -- "$bslug/BRIEF.md (0h old)"'
rm "$sandbox/.claude/checkpoints/$bslug/BRIEF.md"
# Real order seen live: SessionStart compact fires before PostCompact. The umbrella
# folder holds a stranger's latest.md, which must never be named as this session's.
mkdir -p "$sandbox/.claude/checkpoints/$uslug"
printf '# Checkpoint\nsession: stranger · trigger: manual\n' > "$sandbox/.claude/checkpoints/$uslug/latest.md"
uev PreCompact u3 "$ut" | run; out=$(uev SessionStart u3 "$ut" | run)
check "umbrella: SessionStart before PostCompact names own folder + transcript" 'ctx "$out" | grep -qF -- "$bslug/u3.transcript.jsonl" && ctx "$out" | grep -qF "not written yet"'
check "umbrella: never claims another session's latest.md" '! ctx "$out" | grep -qF -- "$uslug/latest.md"'
rm -r "$sandbox/.claude/checkpoints/$uslug"
out=$(uev SessionStart u2 "$ut" | jq -c '.source="startup"' | run)
check "umbrella: startup lists project checkpoints inside it" 'ctx "$out" | grep -qF -- "$bslug/latest.md"'
check "umbrella: one repo below is not a workspace, no project pick" '! ctx "$out" | grep -qF "settle which project"'
mkdir -p "$umb/gamma"; git -C "$umb/gamma" init -q
out=$(uev SessionStart u2 "$ut" | jq -c '.source="startup"' | run)
check "umbrella: two repos -> asks to settle the project, names them" 'ctx "$out" | grep -qF "holds 2 git repos" && ctx "$out" | grep -qF "settle which project" && ctx "$out" | grep -q "recently active: .*beta" && ctx "$out" | grep -q "recently active: .*gamma"'
check "umbrella: hidden folders are never offered as projects" '! ctx "$out" | grep -q "recently active: .*\.wt"'
rm -rf "$umb/gamma"
# Hidden folders: .claude (config, no repo) is touched most but must not win; .wt is a
# worktree container, so the repo inside it wins over alpha.
mkdir -p "$umb/.claude/memory" "$umb/.wt/feat"; git -C "$umb/.wt/feat" init -q
froot=$(git -C "$umb/.wt/feat" rev-parse --show-toplevel); fslug=$(printf '%s' "$froot" | sed 's#[^A-Za-z0-9]#-#g')
ht="$sandbox/hidden.jsonl"
{ for f in .claude/memory/a.md .claude/memory/b.md .claude/x .claude/y .wt/feat/1 .wt/feat/2 alpha/1; do
    jq -nc --arg p "$umb/$f" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'; done; } > "$ht"
uev PreCompact h1 "$ht" | run
check "umbrella: hidden config folder skipped, repo inside worktree container wins" '[ -f "$sandbox/.claude/checkpoints/$fslug/h1.transcript.jsonl" ]'
printf '{"type":"user","message":"x"}\n' > "$sandbox/empty.jsonl"
uev PostCompact u5 "$sandbox/empty.jsonl" | run >/dev/null
check "umbrella: no project in transcript -> a folder of its own, not the shared one" '[ -f "$sandbox/.claude/checkpoints/$uslug--session-u5/latest.md" ] && [ ! -f "$sandbox/.claude/checkpoints/$uslug/latest.md" ]'
uev PostCompact u6 "$sandbox/empty.jsonl" | run >/dev/null
check "umbrella: two sessions in one non-repo folder never share a checkpoint folder" '[ -f "$sandbox/.claude/checkpoints/$uslug--session-u6/latest.md" ] && ! grep -q "session: u6 " "$sandbox/.claude/checkpoints/$uslug--session-u5/latest.md"'
out=$(uev SessionStart u5 "$sandbox/empty.jsonl" | run)
check "umbrella: compact SessionStart points at its own folder, not the other session's" 'ctx "$out" | grep -qF -- "$uslug--session-u5/" && ! ctx "$out" | grep -qF -- "--session-u6"'
out=$(uev SessionStart u7 "$sandbox/empty.jsonl" | jq -c '.source="startup"' | run)
check "umbrella startup: says each session keeps its own folder, names another's as someone else's" 'ctx "$out" | grep -qF "each session here keeps its own checkpoints" && ctx "$out" | grep -qF -- "--session-u" && ! ctx "$out" | grep -q "projects inside this folder: [^.]*--session-"'
rm -rf "$sandbox/.claude/checkpoints/$uslug--session-"*

# A session launched in the umbrella that works only in a repo elsewhere (absolute file
# paths, cd and git -C in shell commands) is filed under that repo, and pinned to it.
out_repo=$(cd "$sandbox" && pwd)/elsewhere/delta; mkdir -p "$out_repo/src"; git -C "$out_repo" init -q
droot=$(git -C "$out_repo" rev-parse --show-toplevel); dslug=$(printf '%s' "$droot" | sed 's#[^A-Za-z0-9]#-#g')
ot="$sandbox/outside.jsonl"
{ jq -nc --arg p "$out_repo/src/a.js" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'
  jq -nc --arg c "cd $out_repo && git status" '{type:"assistant",message:{content:[{type:"tool_use",input:{command:$c}}]}}'
  jq -nc --arg c "git -C $out_repo/src log" '{type:"assistant",message:{content:[{type:"tool_use",input:{command:$c}}]}}'; } > "$ot"
uev PreCompact o1 "$ot" | run
check "outside: work in a repo outside the launch folder is filed under that repo" '[ -f "$sandbox/.claude/checkpoints/$dslug/o1.transcript.jsonl" ]'
check "outside: the session is pinned to it" 'grep -qF -- "$dslug" "$sandbox/.claude/checkpoints/.sessions/o1"'
jq -nc --arg p "$out_repo/src/a.js" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}' > "$sandbox/passing.jsonl"
uev PreCompact o2 "$sandbox/passing.jsonl" | run
check "outside: one file read in passing does not move the session (own folder, unpinned)" '[ -f "$sandbox/.claude/checkpoints/$uslug--session-o2/o2.transcript.jsonl" ] && [ ! -f "$sandbox/.claude/checkpoints/.sessions/o2" ]'

# --- one folder per session: a moved working directory keeps the pinned folder ------
mkdir -p "$umb/delta" "$umb/_wt/feat2"; git -C "$umb/delta" init -q; git -C "$umb/_wt/feat2" init -q
droot=$(git -C "$umb/delta" rev-parse --show-toplevel); dslug2=$(printf '%s' "$droot" | sed 's#[^A-Za-z0-9]#-#g')
pev() { jq -nc --arg e "$1" --arg s "$2" --arg c "$3" --arg m "$full_u" '{hook_event_name:$e,source:"compact",session_id:$s,cwd:$c,transcript_path:"/nonexistent",compact_summary:$m}'; }
pev SessionStart m1 "$umb/beta" | jq -c '.source="startup"' | run >/dev/null
check "pin: a session started in a repo is pinned to its folder" '[ "$(basename "$(cat "$sandbox/.claude/checkpoints/.sessions/m1")")" = "$bslug" ]'
pev PostCompact m1 "$umb/delta" | run >/dev/null
check "pin: after a cd into another repo the summary still lands in the pinned folder" 'ls "$sandbox/.claude/checkpoints/$bslug/"*_m1.md >/dev/null 2>&1 && ! ls "$sandbox/.claude/checkpoints/$dslug2/"*_m1.md >/dev/null 2>&1'
out=$(pev SessionStart m1 "$umb/delta" | run)
check "pin: compact SessionStart names the pinned folder, not the new cwd" 'ctx "$out" | grep -qF -- "$bslug/" && ! ctx "$out" | grep -qF -- "$dslug2"'
rm -r "$sandbox/.claude/checkpoints/$bslug"; pev PostCompact m1 "$umb/delta" | run >/dev/null
check "pin: a pinned folder that was deleted is re-chosen, not resurrected" 'ls "$sandbox/.claude/checkpoints/$dslug2/"*_m1.md >/dev/null 2>&1'
pev SessionStart m2 "$umb" | jq -c '.source="startup"' | run >/dev/null
check "pin: an umbrella start pins nothing (the project is not known yet)" '[ ! -f "$sandbox/.claude/checkpoints/.sessions/m2" ]'
# _wt (not hidden) is a worktree container too: the repo inside it wins over the folder.
wt=$(git -C "$umb/_wt/feat2" rev-parse --show-toplevel); wslug=$(printf '%s' "$wt" | sed 's#[^A-Za-z0-9]#-#g')
{ for f in _wt/feat2/1 _wt/feat2/2 alpha/1; do jq -nc --arg p "$umb/$f" '{type:"assistant",message:{content:[{type:"tool_use",input:{file_path:$p}}]}}'; done; } > "$sandbox/wt.jsonl"
uev PreCompact w1 "$sandbox/wt.jsonl" | run
check "umbrella: a repo inside a plain-named worktree container (_wt) wins" '[ -f "$sandbox/.claude/checkpoints/$wslug/w1.transcript.jsonl" ]'
# The commands locate the folder through checkpoint-dir.sh, which reads the pin via
# $CLAUDE_CODE_SESSION_ID and keys a fresh session like the hook does.
CD="$REPO/scripts/checkpoint-dir.sh"
cdir() { (cd "$1" && HOME="$sandbox" CLAUDE_CODE_SESSION_ID="$2" "$SH" "$CD" ${3:+"$3"}); }
check "checkpoint-dir.sh: executable, bash -n" '[ -x "$CD" ] && bash -n "$CD"'
check "checkpoint-dir: uses the session's pinned folder" '[ "$(basename "$(cdir "$umb/delta" w1)")" = "$wslug" ]'
got=$(cdir "$umb/delta" fresh9)
check "checkpoint-dir: in a repo, picks its root and pins it" '[ "$(basename "$got")" = "$dslug2" ] && [ "$(basename "$(cat "$sandbox/.claude/checkpoints/.sessions/fresh9")")" = "$dslug2" ]'
check "checkpoint-dir: without a session id, falls back to the working directory" '[ "$(basename "$(cdir "$umb/delta" "")")" = "$dslug2" ]'
got=$(cdir "$umb" nr12345678xyz)
check "checkpoint-dir: outside a repo, a folder per session, not pinned" '[ "$(basename "$got")" = "$uslug--session-nr123456" ] && [ -d "$got" ] && [ ! -f "$sandbox/.claude/checkpoints/.sessions/nr12345678xyz" ]'
check "checkpoint-dir: two sessions in one non-repo folder get different folders" '[ "$(cdir "$umb" other999)" != "$got" ]'
check "checkpoint-dir: an explicit folder ignores the pin" '[ "$(basename "$(cdir "$umb" w1 "$umb/delta")")" = "$dslug2" ]'
for f in checkpoint summary brief; do check "/$f locates its folder with checkpoint-dir.sh" "grep -qF 'hooks/harnessoperator/checkpoint-dir.sh' \"$CMDS/$f.md\""; done
check "/checkpoint carries forward only this session's files" "grep -qF 'Carry forward this session' \"$CMDS/checkpoint.md\" && grep -qF 'other:' \"$CMDS/checkpoint.md\""
check "/summary shows only this session's work" "grep -qF 'Only this session' \"$CMDS/summary.md\" && grep -qF 'never items' \"$CMDS/summary.md\""
rm -rf "$sandbox/.claude/checkpoints/$uslug--session-"*
rm -rf "$umb/delta" "$umb/_wt"

# --- compliance check ---------------------------------------------------------
cwd="$sandbox/compliance"; mkdir -p "$cwd"; git -C "$cwd" init -q; dir="$sandbox/.claude/checkpoints/$(git -C "$cwd" rev-parse --show-toplevel | sed 's#[^A-Za-z0-9]#-#g')"
out=$(post s6 $'## Goal\nx\n## Resume here\n1. y')
check "summary missing sections: latest.md marked INCOMPLETE, names the ones it could not fill" 'grep -q "^INCOMPLETE — summary is missing: In progress, Not started\. " "$dir/latest.md"'
check "summary missing State of the world: the hook fills it from the working repo" 'grep -q "^FILLED — the hook added: State of the world " "$dir/latest.md" && grep -qF "$(cd "$cwd" && pwd -P)\`" "$dir/latest.md"'
nr="$sandbox/norepo"; mkdir -p "$nr"; nrdir="$sandbox/.claude/checkpoints/$(cd "$nr" && pwd -P | sed 's#[^A-Za-z0-9]#-#g')--session-nr1"
jq -nc --arg c "$nr" --arg m $'## Goal\nx' '{hook_event_name:"PostCompact",trigger:"auto",session_id:"nr1",cwd:$c,compact_summary:$m}' | run >/dev/null
check "summary missing State of the world: the hook fills it even with no repo" 'grep -q "^- No git repository" "$nrdir/latest.md"'
check "summary missing sections: systemMessage warns user" 'jq -e ".systemMessage|test(\"missing\")" <<<"$out" >/dev/null'
out=$(post s6 $'In progress: None\nNot started: None\nState of the world: clean\nResume here: 1.')
check "complete summary: no INCOMPLETE, no warning" '! grep -q INCOMPLETE "$dir/latest.md" && [ -z "$out" ]'
# The compaction model's own numbered layout: the hook re-heads its sections and reads
# State of the world from the repo the summary names.
frepo="$sandbox/fillrepo"; git init -q "$frepo" && git -C "$frepo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "fill base"
out=$(post s7 "<summary>
1. Primary Request and Intent: build it in \`$frepo/src/a.py\`
7. **Pending Tasks:**
   - finish the parser
   1. a numbered item that is not a heading
8. Current Work: the parser
9. **Optional Next Step:**
   run the tests
</summary>")
check "numbered layout: all four sections filled, no INCOMPLETE, no warning" 'grep -q "^FILLED — the hook added: In progress, Not started, State of the world, Resume here" "$dir/latest.md" && ! grep -q INCOMPLETE "$dir/latest.md" && [ -z "$out" ]'
check "numbered layout: Pending Tasks body kept whole, stops at the next section" 'sed -n "/^## In progress \/ Not started/,/^## State/p" "$dir/latest.md" | grep -q "numbered item that is not" && ! sed -n "/^## In progress \/ Not started/,/^## State/p" "$dir/latest.md" | grep -q "Current Work"'
check "numbered layout: State of the world names the repo from the summary" 'grep -qF "$(cd "$frepo" && pwd -P)\`" "$dir/latest.md" && grep -q "head [0-9a-f]* fill base" "$dir/latest.md"'
check "numbered layout: Resume here from the next step, without the summary tags" 'sed -n "/^## Resume here/,\$p" "$dir/latest.md" | grep -q "run the tests" && ! sed -n "/^---$/,\$p" "$dir/latest.md" | grep -q "summary>"'
out=$(post s8 $'## 7. Pending Tasks\n### Not yet\n- heading body\n## 8. Current Work\n- not this')
check "markdown layout: a subheading stays inside the section, the next ## ends it" 'sed -n "/^## In progress \/ Not started/,/^## State/p" "$dir/latest.md" | grep -q "heading body" && ! sed -n "/^## In progress \/ Not started/,/^## State/p" "$dir/latest.md" | grep -q "not this"'

# --- retention ----------------------------------------------------------------
full=$'In progress\nNot started\nState of the world\nResume here'
for i in $(seq -w 1 12); do touch -t 2026010100$i "$dir/2026-01-01_0000${i}_old$i.md"; done
: > "$dir/ancient.transcript.jsonl"; touch -t 202001010000 "$dir/ancient.transcript.jsonl"
: > "$dir/fresh.transcript.jsonl"
post s6 "$full" >/dev/null
check "retention: keeps newest 10 dated summaries" '[ $(find "$dir" -name "20*_*.md" | wc -l) -eq 10 ]'
check "retention: newest summary survives" '[ -n "$(find "$dir" -name "*_s6.md")" ]'
check "retention: transcript older than 60 days deleted" '[ ! -e "$dir/ancient.transcript.jsonl" ]'
check "retention: fresh transcript kept" '[ -e "$dir/fresh.transcript.jsonl" ]'
check "retention: latest.md and CHECKPOINT.md never pruned" 'echo m > "$dir/CHECKPOINT.md"; post s6 "$full" >/dev/null; [ -f "$dir/CHECKPOINT.md" ] && [ -f "$dir/latest.md" ]'
jq -nc --arg c "$cwd" --arg m "$full" '{hook_event_name:"PostCompact",session_id:"s7",cwd:$c,compact_summary:$m}' | HO_CHECKPOINT_KEEP=3 HOME="$sandbox" "$SH" "$HOOK"
check "retention: HO_CHECKPOINT_KEEP overrides the limit" '[ $(find "$dir" -name "20*_*.md" | wc -l) -eq 3 ]'

# --- startup pointer ----------------------------------------------------------
st() { jq -nc --arg c "$1" --arg s "${2:-new}" '{hook_event_name:"SessionStart",source:"startup",session_id:$s,cwd:$c}' | run; }
out=$(st "$cwd")
check "startup: points at newest checkpoint with age" 'ctx "$out" | grep -qE "Last work checkpoint .*(CHECKPOINT|latest)\.md \([0-9]+[hd] old\)"'
check "startup: does not tell model to load it" 'ctx "$out" | grep -q "only if"'
out=$(st "/Volumes/Test Dir/never-compacted" new2)
check "startup without checkpoint: silent, no folder" '[ -z "$out" ] && [ ! -d "$sandbox/.claude/checkpoints/-Volumes-Test-Dir-never-compacted" ]'

# --- privacy ------------------------------------------------------------------
check "privacy: checkpoint folder is owner-only (700)" '[ "$(perm "$dir")" = 700 ]'
check "privacy: latest.md is owner-only (600)" '[ "$(perm "$dir/latest.md")" = 600 ]'

# --- install.sh / uninstall.sh ------------------------------------------------
ih="$sandbox/ihome"; C="$ih/.claude"; mkdir -p "$C"
S="$C/settings.json"; IH="$C/hooks/harnessoperator/checkpoint.sh"
echo '{"model":"keep","hooks":{"SessionStart":[{"matcher":".*","hooks":[{"type":"command","command":"other-tool"}]}]}}' > "$S"
printf '# My rules\nkeep me\n' > "$C/CLAUDE.md"
inst() { HOME="$1" "$SH" "$REPO/install.sh" >/dev/null 2>&1; }
inst "$ih"; inst "$ih"; cp "$C/CLAUDE.md" "$sandbox/md2"; inst "$ih"
count() { jq --arg c "$IH" "[.hooks.$1[]?.hooks[] | select(.command==\$c)] | length" "$S"; }
check "install: hook installed and executable" '[ -x "$IH" ]'
check "install: commands installed" '[ -f "$C/commands/checkpoint.md" ] && [ -f "$C/commands/summary.md" ] && [ -f "$C/commands/swarm.md" ] && [ -f "$C/commands/adventure.md" ] && [ -f "$C/commands/context-audit.md" ] && [ -f "$C/commands/compact-check.md" ] && [ -f "$C/commands/lesson.md" ] && [ -f "$C/commands/decision.md" ] && [ -f "$C/commands/brief.md" ] && [ -f "$C/commands/doctor.md" ] && [ -f "$C/commands/cure.md" ] && [ -f "$C/commands/define-done.md" ] && [ -f "$C/commands/is-done.md" ] && [ -f "$C/commands/done.md" ] && [ -f "$C/commands/idea.md" ] && [ -f "$C/commands/plan.md" ] && [ -f "$C/commands/prepare.md" ]'
check "install: helper scripts beside the hook, executable" '[ -x "$(dirname "$IH")/context-inventory.sh" ] && [ -x "$(dirname "$IH")/compact-check.sh" ] && [ -x "$(dirname "$IH")/lesson-search.sh" ] && [ -x "$(dirname "$IH")/decision-log.sh" ] && [ -x "$(dirname "$IH")/lesson-mine.sh" ] && [ -x "$(dirname "$IH")/done-contract.sh" ]'
check "install: /distill and its scripts" '[ -f "$C/commands/distill.md" ] && [ -x "$(dirname "$IH")/distill-gather.sh" ] && [ -x "$(dirname "$IH")/distill-check.sh" ]'
check "install: /router and its script" '[ -f "$C/commands/router.md" ] && [ -x "$(dirname "$IH")/router.sh" ]'
for e in PreCompact PostCompact SessionStart; do
  check "install x3: exactly one $e entry (idempotent)" '[ "$(count $e)" = 1 ]'
done
IG="$(dirname "$IH")/evidence-gate.sh"
gcount() { jq --arg c "$IG" "[.hooks.$1[]?.hooks[] | select(.command==\$c)] | length" "$S"; }
check "install x3: evidence gate executable, exactly one Stop entry" '[ -x "$IG" ] && [ "$(gcount Stop)" = 1 ] && [ "$(gcount SessionStart)" = 0 ]'
IBG="$(dirname "$IH")/brief-guard.sh"
check "install x3: brief guard executable, one PreToolUse entry matching Edit and Write" \
  '[ -x "$IBG" ] && [ "$(jq --arg c "$IBG" "[.hooks.PreToolUse[]?.hooks[] | select(.command==\$c)] | length" "$S")" = 1 ] && jq -r --arg c "$IBG" ".hooks.PreToolUse[] | select(any(.hooks[]; .command==\$c)) | .matcher" "$S" | grep -q "^Edit|Write|"'
ICG="$(dirname "$IH")/checkpoint-guard.sh"
check "install x3: checkpoint guard executable, one PreToolUse entry covering Edit, Write and Bash" \
  '[ -x "$ICG" ] && [ "$(jq --arg c "$ICG" "[.hooks.PreToolUse[]?.hooks[] | select(.command==\$c)] | length" "$S")" = 1 ] && jq -r --arg c "$ICG" ".hooks.PreToolUse[] | select(any(.hooks[]; .command==\$c)) | .matcher" "$S" | grep -q "^Edit|Write|MultiEdit|Bash|"'
for src in compact startup; do
  check "install: SessionStart matcher covers $src" \
    "jq -e --arg c \"\$IH\" '.hooks.SessionStart[] | select(.matcher as \$m | \"$src\"|test(\"^(\"+\$m+\")\$\")) | .hooks[] | select(.command==\$c)' \"\$S\" >/dev/null"
done
check "install: other hooks and settings preserved" 'jq -e ".model==\"keep\" and ([.hooks.SessionStart[].hooks[].command] | index(\"other-tool\"))" "$S" >/dev/null'
check "install: settings.json backed up" 'ls "$C"/settings.json.bak-harnessoperator-* >/dev/null 2>&1'
check "install: own CLAUDE.md content kept" 'grep -q "keep me" "$C/CLAUDE.md"'
check "install x3: one compact-instructions block" '[ $(grep -c "harnessoperator:compact-instructions:begin" "$C/CLAUDE.md") -eq 1 ]'
check "install: block requires all four headings (matches hook)" 'grep -q "Always write all four headings" "$C/CLAUDE.md"'
check "install: re-install does not grow CLAUDE.md" 'cmp -s "$sandbox/md2" "$C/CLAUDE.md"'

ih2="$sandbox/ihome2"; mkdir -p "$ih2/.claude"; printf '## Compact instructions\nmine\n' > "$ih2/.claude/CLAUDE.md"
inst "$ih2"
check "install: hand-written Compact instructions left alone" '! grep -q harnessoperator "$ih2/.claude/CLAUDE.md" && grep -q mine "$ih2/.claude/CLAUDE.md"'
ih3="$sandbox/ihome3"; mkdir -p "$ih3/.claude"; echo '{broken' > "$ih3/.claude/settings.json"
HOME="$ih3" "$SH" "$REPO/install.sh" >/dev/null 2>&1; rc=$?
check "install: invalid settings.json -> refuses, unchanged" '[ $rc -ne 0 ] && [ "$(cat "$ih3/.claude/settings.json")" = "{broken" ]'

mkdir -p "$C/checkpoints/x"; echo keep > "$C/checkpoints/x/latest.md"
HOME="$ih" "$SH" "$REPO/uninstall.sh" >/dev/null 2>&1
check "uninstall: our hooks removed" '[ "$(count PreCompact)$(count PostCompact)$(count SessionStart)$(gcount Stop)" = 0000 ] && [ ! -e "$IG" ] && [ ! -e "$IBG" ] && [ "$(jq "[.hooks.PreToolUse[]?] | length" "$S")" = 0 ]'
check "uninstall: other hooks and settings kept" 'jq -e ".model==\"keep\" and ([.hooks.SessionStart[].hooks[].command] | index(\"other-tool\"))" "$S" >/dev/null'
check "uninstall: hook, helper and commands removed" '[ ! -e "$IH" ] && [ ! -e "$(dirname "$IH")" ] && [ ! -e "$C/commands/checkpoint.md" ] && [ ! -e "$C/commands/summary.md" ] && [ ! -e "$C/commands/swarm.md" ] && [ ! -e "$C/commands/adventure.md" ] && [ ! -e "$C/commands/context-audit.md" ] && [ ! -e "$C/commands/compact-check.md" ] && [ ! -e "$C/commands/lesson.md" ] && [ ! -e "$C/commands/decision.md" ] && [ ! -e "$C/commands/brief.md" ] && [ ! -e "$C/commands/cure.md" ] && [ ! -e "$C/commands/define-done.md" ] && [ ! -e "$C/commands/done.md" ]'
check "uninstall: compact block removed, own content kept" '! grep -q harnessoperator "$C/CLAUDE.md" && grep -q "keep me" "$C/CLAUDE.md"'
check "uninstall: checkpoints kept" '[ -f "$C/checkpoints/x/latest.md" ]'

# --- context inventory (/context-audit's script) ------------------------------------
INV="$REPO/scripts/context-inventory.sh"
check "context-inventory.sh: executable, bash -n" '[ -x "$INV" ] && bash -n "$INV"'
ca="$sandbox/ctx"; mkdir -p "$ca/mem"
printf 'Rules\nKeep `<br>` as an example.\nOops </strong></p> left over.\nKey file: /Users/nobody-ho-test/gone.env\n```\n/Users/nobody/in-a-fence\n```\nAPI LIVE 2020-01-02 on the box.\n' "$ca" > "$ca/CLAUDE.md"
printf 'short file, loaded in full\n' > "$ca/RULES.md"
printf -- '- [A](a.md) — ok\n- [B](b.md) — missing\n' > "$ca/mem/MEMORY.md"
# a.md is a topic file: it links one note by [[name]] and one by (file.md), so both are
# reachable one hop from the index; orphan.md is reachable from nowhere.
printf 'See [[hub-note]] and [sub](sub.md).\n' > "$ca/mem/a.md"
: > "$ca/mem/hub-note.md"; : > "$ca/mem/sub.md"; : > "$ca/mem/orphan.md"
cut=$(head -c 20 "$ca/CLAUDE.md")
jq -nc --arg p1 "$ca/CLAUDE.md" --arg c1 "$cut" --arg p2 "$ca/RULES.md" --rawfile c2 "$ca/RULES.md" --arg p3 "$ca/mem/MEMORY.md" --rawfile c3 "$ca/mem/MEMORY.md" '
  {timestamp:"2026-01-01T00:00:00Z", attachment:{type:"instructions", files:[
    {path:$p1, type:"User", content:$c1}, {path:$p2, type:"Project", content:$c2}, {path:$p3, type:"AutoMem", content:$c3}]}},
  {attachment:{type:"hook_additional_context", hookName:"SessionStart", content:["0123456789"]}},
  {attachment:{type:"skill_listing", skillCount:3, content:("- tiny\n- big: " + ("y" * 390) + "\n  second line of big\n- mid: abc")}},
  {attachment:{type:"mcp_instructions_delta", addedBlocks:["## srv-one\nbe nice"]}},
  {attachment:{type:"output_style_instructions", style:{name:"Terse", prompt:"short"}}}' > "$ca/t.jsonl"
echo 'not json' >> "$ca/t.jsonl"
inv=$(HOME="$sandbox" "$SH" "$INV" "$ca/t.jsonl" 2>&1); rc=$?
check "inventory: rc=0 on a transcript with junk lines" '[ $rc -eq 0 ]'
check "inventory: every source in the table" 'for s in "$ca/CLAUDE.md" "$ca/RULES.md" "skill listing (3 skills)" "MCP instructions: srv-one" "output style: Terse" "| hook | SessionStart"; do grep -qF -- "$s" <<<"$inv" || exit 1; done'
check "inventory: biggest item first" '[ "$(grep -m1 -E "^\| [0-9]+ \|" <<<"$inv" | cut -d"|" -f4 | tr -d " ")" = skills ]'
check "inventory: 7 rows, total is their sum" '[ "$(grep -cE "^\| [0-9]+ \|" <<<"$inv")" = 7 ] && [ "$(grep -F "total measured" <<<"$inv" | cut -d"|" -f3 | tr -d " *")" = "$(grep -E "^\| [0-9]+ \|" <<<"$inv" | cut -d"|" -f3 | awk "{s+=\$1} END{print s}")" ]'
check "inventory: prefix-only copy reported TRUNCATED" 'grep -qF "TRUNCATED: $ca/CLAUDE.md" <<<"$inv"'
check "inventory: full copy (minus final newline) is ok" 'grep -qF "ok: $ca/RULES.md" <<<"$inv"'
check "inventory: memory link to missing file found" 'grep -A1 "links to missing files: 1" <<<"$inv" | grep -qF b.md'
check "inventory: unreachable memory file found" 'grep -A1 "unreachable (not in the index, not one link away): 1" <<<"$inv" | grep -qF orphan.md'
check "inventory: notes one link away counted fine, not listed" 'grep -qF "linked from a topic file it links (fine): 2" <<<"$inv" && ! grep -qE "^  - (hub-note|sub)\.md" <<<"$inv"'
check "inventory: dead path in prose found" 'grep -qF "/Users/nobody-ho-test/gone.env" <<<"$inv"'
check "inventory: path inside a code fence ignored" '! grep -qF "in-a-fence" <<<"$inv"'
check "inventory: stray HTML found, <br> in backticks ignored" 'grep -qF "</strong></p>" <<<"$inv" && ! grep -F "CLAUDE.md:" <<<"$inv" | grep -qF "<br>"'
check "inventory: old dated LIVE claim found" 'grep -qF "LIVE 2020-01-02" <<<"$inv"'
check "inventory: skill entries ranked, multi-line entry counted whole" 'grep -A4 "Skill listing — largest" <<<"$inv" | grep -qF "3 entries" && [ "$(grep -m1 -E "^- (big|mid|tiny) —" <<<"$inv")" = "- big — 418 chars (≈105 tokens)" ]'
( cd "$sandbox" && HOME="$sandbox/nohome" "$SH" "$INV" >/dev/null 2>&1 ); rc=$?
check "inventory: no transcript -> clear error, rc!=0" '[ $rc -ne 0 ]'
check "/context-audit runs the installed script and gates edits on approval" "grep -qF 'hooks/harnessoperator/context-inventory.sh' \"$CMDS/context-audit.md\" && grep -qi 'only after the user' \"$CMDS/context-audit.md\""

# --- compact check (/compact-check's script) ---------------------------------------------
CC="$REPO/scripts/compact-check.sh"
check "compact-check.sh: executable, bash -n" '[ -x "$CC" ] && bash -n "$CC"'
cc="$sandbox/cc"; mkdir -p "$cc"; git init -q "$cc/repo"; : > "$cc/repo/edited.txt"
ccroot=$(git -C "$cc/repo" rev-parse --show-toplevel)   # symlink-free, as the script keys it
ccdir="$sandbox/.claude/checkpoints/$(printf '%s' "$ccroot" | sed 's#[^A-Za-z0-9]#-#g')"
mkdir -p "$ccdir"; echo cp > "$ccdir/CHECKPOINT.md"
# usage <input> <cache_read> <cache_creation> [sidechain]: one assistant entry.
usage() { jq -nc --argjson i "$1" --argjson r "$2" --argjson c "$3" --argjson s "${4:-false}" --arg f "$cc/repo/edited.txt" '
  {type:"assistant", isSidechain:$s, message:{model:"claude-test-1", usage:{input_tokens:$i, cache_read_input_tokens:$r, cache_creation_input_tokens:$c, output_tokens:999999},
   content:[{type:"tool_use", name:"Edit", input:{file_path:$f}}]}}'; }
{ usage 5 90000 5000; echo 'not json'; echo 42; printf '{"type":"user","message":"hello"}\n'
  usage 2 140000 1998; usage 1 3000 0 true; } > "$cc/t.jsonl"
ccrun() { ( cd "$sandbox" && HOME="$sandbox" "$SH" "$CC" "$@" 2>&1 ); }
out=$(ccrun "$cc/t.jsonl"); rc=$?
check "compact-check: rc=0 on a transcript with junk lines" '[ $rc -eq 0 ]'
check "compact-check: size = last main-thread usage (input + cache read + cache creation), output and sidechain ignored" 'grep -qF "context: 142000 of 200000 tokens (71%)" <<<"$out"'
check "compact-check: 200k window is stated as an assumption" 'grep -qE "^window: 200000 — ASSUMED" <<<"$out"'
check "compact-check: 71% -> soon" 'grep -qE "^should compact: soon" <<<"$out"'
check "compact-check: touched repo listed with uncommitted count and no remote" 'grep -qF -- "- $ccroot — branch " <<<"$out" && grep -F -- "- $ccroot" <<<"$out" | grep -qF "1 uncommitted files, no remote"'
check "compact-check: checkpoint of a touched repo found, with age" 'grep -qE "CHECKPOINT\.md \([0-9]+[smhd] old\)" <<<"$out"'
check "compact-check: never prints message content" '! grep -qF hello <<<"$out"'
out=$(HO_CONTEXT_WINDOW=1000000 ccrun "$cc/t.jsonl")
check "compact-check: HO_CONTEXT_WINDOW overrides the window (14% -> no)" 'grep -qF "of 1000000 tokens (14%)" <<<"$out" && grep -qE "^should compact: no" <<<"$out" && grep -qF "set by HO_CONTEXT_WINDOW" <<<"$out"'
usage 10 250000 0 > "$cc/big.jsonl"
out=$(ccrun "$cc/big.jsonl")
check "compact-check: past 200k -> 1M window inferred" 'grep -qF "250010 of 1000000 tokens (25%)" <<<"$out" && grep -qF "inferred" <<<"$out"'
usage 0 160000 0 > "$cc/full.jsonl"
check "compact-check: 80% -> yes" 'ccrun "$cc/full.jsonl" | grep -qE "^should compact: yes"'
printf '{"type":"user","message":"hello"}\nnot json\n' > "$cc/nousage.jsonl"
out=$(ccrun "$cc/nousage.jsonl"); rc=$?
check "compact-check: transcript without usage -> clear message, rc=2" '[ $rc -eq 2 ] && grep -q "cannot be measured" <<<"$out"'
out=$(ccrun "$cc/missing.jsonl"); rc=$?
check "compact-check: missing transcript -> clear message, rc=1" '[ $rc -eq 1 ] && grep -q "No session transcript" <<<"$out"'
# Two sessions in one project folder: the session id must win over "newest file".
pj="$sandbox/.claude/projects/-some-project"; mkdir -p "$pj"
cp "$cc/t.jsonl" "$pj/mine.jsonl"; sleep 1; cp "$cc/big.jsonl" "$pj/neighbour.jsonl"
out=$(CLAUDE_CODE_SESSION_ID=mine ccrun)
check "compact-check: picks this session's transcript by CLAUDE_CODE_SESSION_ID, not the newest" 'grep -qF "mine.jsonl" <<<"$out" && grep -qF "142000 of" <<<"$out"'
check "/compact-check runs the installed script, stays read-only and fixes the verdict shape" "grep -qF 'hooks/harnessoperator/compact-check.sh' \"$CMDS/compact-check.md\" && grep -qi 'never start a compaction' \"$CMDS/compact-check.md\" && grep -q '^COMPACT: ' \"$CMDS/compact-check.md\" && grep -q '^SAFE NOW: ' \"$CMDS/compact-check.md\""

# --- lesson search (/lesson's script) ------------------------------------------------
LS="$REPO/scripts/lesson-search.sh"
check "lesson-search.sh: executable, bash -n" '[ -x "$LS" ] && bash -n "$LS"'
lh="$sandbox/lhome"; lp="$sandbox/lproj"; mkdir -p "$lh/.claude" "$lp/sub"; git -C "$lp" init -q
lmem="$lh/.claude/projects/$(printf '%s' "$lp" | sed 's#[^A-Za-z0-9]#-#g')/memory"; mkdir -p "$lmem"
printf '# Global\n- Open the PR and stop.\n@~/.claude/extra.md\nUse `@not-an-import.md` as text.\n' > "$lh/.claude/CLAUDE.md"
printf 'Imported: never force-push main.\n' > "$lh/.claude/extra.md"
printf '# Project\n- Run the tests before a PR.\n' > "$lp/CLAUDE.md"
printf -- '- [Merge rule](merge-rule.md) — open the PR, never merge\n' > "$lmem/MEMORY.md"
printf -- '---\nname: merge-rule\ndescription: open the PR, never merge it\nmetadata:\n  type: feedback\n---\n\n**Never merge.** The PR stays open.\n' > "$lmem/merge-rule.md"
printf -- '---\nname: history\ndescription: what shipped in March\nmetadata:\n  type: project\n---\n\nPR #4 merged; the PR is closed.\n' > "$lmem/history.md"
lout=$(cd "$lp/sub" && HOME="$lh" "$SH" "$LS" PR force-push 2>&1); rc=$?
check "lesson-search: rc=0, lists all three homes" '[ $rc -eq 0 ] && grep -qF "global (every project): $lh/.claude/CLAUDE.md" <<<"$lout" && grep -qF "this repo (committed" <<<"$lout" && grep -qF "auto memory (this machine only): $lmem/" <<<"$lout"'
check "lesson-search: finds the rule in the global file and the project file" 'grep -qF "$lh/.claude/CLAUDE.md:2:- Open the PR" <<<"$lout" && grep -qF "$lp/CLAUDE.md:2:- Run the tests before a PR" <<<"$lout"'
check "lesson-search: follows an @import, not one inside a code span" 'grep -qF "extra.md:1:Imported: never force-push" <<<"$lout" && ! grep -qF "not-an-import" <<<"$lout"'
check "lesson-search: memory index and feedback notes searched in full" 'grep -qF "MEMORY.md:1:" <<<"$lout" && grep -qF "merge-rule.md:8:**Never merge.**" <<<"$lout"'
check "lesson-search: project notes match only by description, not history" 'grep -c "history.md" <<<"$lout" | grep -qx 0'
lout=$(cd "$lp" && HOME="$lh" "$SH" "$LS" zebra 2>&1)
check "lesson-search: no match says so" 'grep -qF "none: nothing written down mentions these words yet" <<<"$lout"'
( cd "$lp" && HOME="$lh" "$SH" "$LS" >/dev/null 2>&1 ); rc=$?
check "lesson-search: no keyword -> usage, rc!=0" '[ $rc -ne 0 ]'
check "/lesson runs the installed script, never strengthens the user's words, asks on conflict" "grep -qF 'hooks/harnessoperator/lesson-search.sh' \"$CMDS/lesson.md\" && grep -qi 'never strengthen' \"$CMDS/lesson.md\" && grep -qi 'contradicting rule' \"$CMDS/lesson.md\""

# --- lesson mining (/lesson mine's script) -------------------------------------------
LM="$REPO/scripts/lesson-mine.sh"
check "lesson-mine.sh: executable, bash -n" '[ -x "$LM" ] && bash -n "$LM"'
ltd="$lh/.claude/projects/$(printf '%s' "$lp" | sed 's#[^A-Za-z0-9]#-#g')"; mkdir -p "$ltd"
la() { jq -nc --arg t "$1" '{type:"assistant",sessionId:"sess1234x",message:{content:[{type:"text",text:$t}]}}'; }
lu() { jq -nc --arg t "$1" --arg ts "$2" '{type:"user",sessionId:"sess1234x",timestamp:$ts,message:{content:$t}}'; }
{ la "I installed it with npm."; lu "No, I told you to use bun in this repo." "2026-11-20T10:00:00Z"
  la "Shall I deploy it now?"; lu "No need" "2026-11-20T10:05:00Z"
  lu "Stop" "2026-11-20T10:06:00Z"
  jq -nc '{type:"user",isMeta:true,message:{content:"Stop hook feedback: never claim that"}}'
  jq -nc '{type:"user",message:{content:[{type:"tool_result",content:"you forgot again! never"}]}}'
  jq -nc '{type:"user",origin:{kind:"task-notification"},message:{content:"agent says: never do X, I told you"}}'
  lu "Task (from the session that started this one): never merge, I told you" "2026-11-20T10:07:00Z"
  jq -nc '{type:"user",isSidechain:true,message:{content:"No, I told you already"}}'
  echo 'not json'; } > "$ltd/s1.jsonl"
cp "$ltd/s1.jsonl" "$ltd/s1-fork.jsonl"   # a forked session carries the same messages
lu "Why did you delete it? I told you to keep it." "2020-01-01T00:00:00Z" > "$ltd/s0.jsonl"; touch -t 202001010000 "$ltd/s0.jsonl"
mout=$(cd "$lp" && HOME="$lh" "$SH" "$LM" 2>&1); rc=$?
check "lesson-mine: finds the typed correction, with the reply it answered" '[ $rc -eq 0 ] && grep -qF "USER: No, I told you to use bun" <<<"$mout" && grep -qF "AFTER: …I installed it with npm." <<<"$mout" && grep -qF "sess1234" <<<"$mout"'
check "lesson-mine: exactly one candidate, even with a forked copy (no answers, orders, hook notes, tool output, agents, forwarded tasks, sidechains)" 'grep -c "USER:" <<<"$mout" | grep -qx 1 && grep -qF "1 messages read like corrections" <<<"$mout"'
check "lesson-mine: transcripts older than the window are skipped" '! grep -qF "Why did you delete" <<<"$mout" && grep -qF "Scanned 2 transcripts from the last 30 days" <<<"$mout"'
mout=$(cd "$lp" && HOME="$lh" "$SH" "$LM" 100000 2>&1)
check "lesson-mine: a wider window finds the older one, newest first" 'grep -qF "Why did you delete" <<<"$mout" && [ "$(grep -m1 "USER:" <<<"$mout" | grep -c bun)" = 1 ]'
( cd "$lp" && HOME="$lh" "$SH" "$LM" lots >/dev/null 2>&1 ); rc=$?
check "lesson-mine: bad argument -> usage, rc!=0" '[ $rc -ne 0 ]'
mout=$(cd "$sandbox" && HOME="$lh" "$SH" "$LM" 2>&1); rc=$?
check "lesson-mine: no transcripts here -> says so, suggests all, rc=0" '[ $rc -eq 0 ] && grep -qF "lesson-mine.sh 30 all" <<<"$mout"'
check "/lesson mine runs the installed script and files nothing without the user's pick" "grep -qF 'hooks/harnessoperator/lesson-mine.sh' \"$CMDS/lesson.md\" && grep -qi 'never file a mined lesson without the user' \"$CMDS/lesson.md\""

# --- distill (/distill's two scripts) ------------------------------------------------
DG="$REPO/scripts/distill-gather.sh"; DC="$REPO/scripts/distill-check.sh"
check "distill-gather.sh, distill-check.sh: executable, bash -n" '[ -x "$DG" ] && bash -n "$DG" && [ -x "$DC" ] && bash -n "$DC"'
dh="$sandbox/dhome"; dp="$sandbox/work/shop-site"; mkdir -p "$dp" "$dh/.claude/projects/-umbrella" "$dh/.claude/checkpoints"
dp=$(cd "$dp" && pwd -P)
dcp="$dh/.claude/checkpoints/$(printf '%s' "$dp" | sed 's#[^A-Za-z0-9]#-#g')"; mkdir -p "$dcp"
echo "# Checkpoint" > "$dcp/CHECKPOINT.md"; echo "#!/bin/sh" > "$dp/build.sh"
# The session was started in a parent folder, so only its entries' cwd names the project.
dt="$dh/.claude/projects/-umbrella/aaaaaaaa-1111-2222-3333-444444444444.jsonl"
du_() { jq -nc --arg t "$1" --arg c "$dp" '{type:"user",sessionId:"aaaaaaaa-1111",timestamp:"2026-11-20T10:00:00Z",cwd:$c,message:{content:$t}}'; }
dtool() { jq -nc --arg id "$1" --arg n "$2" --argjson i "$3" '{type:"assistant",sessionId:"aaaaaaaa-1111",timestamp:"2026-11-20T10:01:00Z",message:{content:[{type:"tool_use",id:$id,name:$n,input:$i}]}}'; }
{ du_ "Build the shop site for Acme"
  dtool t1 Bash '{"command":"sh build.sh --site acme"}'
  dtool t2 Bash '{"command":"sh build.sh --site acme"}'
  dtool t3 Bash '{"command":"API_TOKEN=abcdef123456789 curl -H \"Authorization: Bearer abcdefghijklmnop1234\" https://example.test"}'
  dtool t4 Write "$(jq -nc --arg f "$dp/build.sh" '{file_path:$f}')"
  dtool t5 Write '{"file_path":"/nonexistent/old-try.js"}'
  dtool t6 Skill '{"skill":"frontend-design"}'
  jq -nc '{type:"user",sessionId:"aaaaaaaa-1111",timestamp:"2026-11-20T10:02:00Z",message:{content:[{type:"tool_result",tool_use_id:"t1",is_error:true,content:"Exit code 1: no such template"}]}}'
  jq -nc '{type:"user",isCompactSummary:true,message:{content:"This session is being continued SUMMARYTEXT"}}'
  jq -nc '{type:"user",isSidechain:true,message:{content:"orchestrator words"}}'
  du_ "No, use the dark theme"
  echo 'not json'; } > "$dt"
cp "$dt" "$dh/.claude/projects/-umbrella/bbbbbbbb-fork.jsonl"   # a fork repeats every entry
ln "$dt" "$dcp/aaaaaaaa-1111-2222-3333-444444444444.transcript.jsonl"   # the PreCompact hardlink
gout=$(HOME="$dh" "$SH" "$DG" shop "$dp" 2>&1); rc=$?
gev="$dh/.claude/distill/shop/evidence"
check "distill-gather: finds the session by working directory, and its checkpoint" '[ $rc -eq 0 ] && grep -qF "aaaaaaaa-1111-2222-3333-444444444444" <<<"$gout" && grep -qF "$dcp/CHECKPOINT.md" <<<"$gout"'
check "distill-gather: asks.md has what the user typed, oldest first, nothing else" 'grep -qF "Build the shop site for Acme" "$gev/asks.md" && grep -qF "No, use the dark theme" "$gev/asks.md" && ! grep -qE "SUMMARYTEXT|orchestrator words|no such template" "$gev/asks.md"'
check "distill-gather: a command run twice counts 2, even with a forked copy and a hardlink" "grep -qE '^2[[:space:]].*sh build.sh --site acme' \"\$gev/commands.tsv\" && grep -qF '3 shell commands run, 2 distinct' <<<\"\$gout\""
check "distill-gather: secret values are blanked before anything is written" '! grep -rqE "abcdef123456789|abcdefghijklmnop1234" "$dh/.claude/distill" && grep -qF "[REDACTED]" "$gev/commands.tsv"'
check "distill-gather: files.tsv says which written files still exist" "grep -qE 'yes[[:space:]]+.*build.sh' \"\$gev/files.tsv\" && grep -qE 'gone[[:space:]]+/nonexistent/old-try.js' \"\$gev/files.tsv\""
check "distill-gather: errors.md pairs the failure with the call; tools.tsv names the skill" 'grep -qF "CALL: sh build.sh --site acme" "$gev/errors.md" && grep -qF "no such template" "$gev/errors.md" && grep -qF "Skill:frontend-design" "$gev/tools.tsv"'
check "distill-gather: the pack is private (700)" '[ "$(perm "$dh/.claude/distill/shop")" = 700 ]'
HOME="$dh" "$SH" "$DG" "Bad Name" "$dp" >/dev/null 2>&1; rc=$?
check "distill-gather: bad pack name or no terms -> rc!=0" '[ $rc -ne 0 ] && ! HOME="$dh" "$SH" "$DG" shop >/dev/null 2>&1'
gout=$(HOME="$dh" "$SH" "$DG" none nosuchkeyword 2>&1); rc=$?
check "distill-gather: nothing matched -> says so, rc=0" '[ $rc -eq 0 ] && grep -qF "No transcripts matched" <<<"$gout"'

dsk="$sandbox/skills/shop-site"; mkdir -p "$dsk/references" "$dsk/scripts" "$dsk/examples"
printf -- '---\nname: shop-site\ndescription: Builds a shop site for a small business from its brand and product list. Use when asked for a shop, store or catalogue site.\n---\n## Inputs\nbusiness name\n## Stages\n1. Build: run scripts/build.sh, see references/gotchas.md\n## Human gates\nDeploy: ask.\n' > "$dsk/SKILL.md"
printf '# Gotchas\nDo not use the light template: it failed.\n' > "$dsk/references/gotchas.md"
printf '#!/usr/bin/env bash\necho "$1"\n' > "$dsk/scripts/build.sh"; chmod +x "$dsk/scripts/build.sh"
printf 'Distilled from the Acme run.\n' > "$dsk/PROVENANCE.md"; printf 'Acme hero text\n' > "$dsk/examples/hero.md"
cout=$("$SH" "$DC" "$dsk" --forbid Acme 2>&1); rc=$?
check "distill-check: a complete package passes; the source value may stay in PROVENANCE and examples" '[ $rc -eq 0 ] && grep -qF "0 failed" <<<"$cout"'
echo 'See references/stage-2.md. Welcome to Acme.' >> "$dsk/SKILL.md"
printf 'curl -H "Authorization: Bearer abcdefghijklmnopqrstuvwx" x\n' > "$dsk/references/api.md"
cout=$("$SH" "$DC" "$dsk" --forbid Acme 2>&1); rc=$?
check "distill-check: a named file that is missing, a leftover source value and a secret each fail" '[ $rc -ne 0 ] && grep -qF "references/stage-2.md, which is not in the package" <<<"$cout" && grep -qE "FAIL  SKILL.md:[0-9]+ still says .Acme." <<<"$cout" && grep -qE "FAIL  references/api.md:1 looks like a secret" <<<"$cout"'
check "distill-check: never prints the secret value; warns about a file nothing points to" '! grep -qF "abcdefghijklmnopqrstuvwx" <<<"$cout" && grep -qF "WARN  references/api.md is shipped but nothing tells" <<<"$cout"'
mv "$dsk" "$sandbox/skills/other-name"; cout=$("$SH" "$DC" "$sandbox/skills/other-name" 2>&1)
check "distill-check: name must match the folder; no folder -> usage, rc!=0" 'grep -qF "is not the folder name" <<<"$cout" && ! "$SH" "$DC" "$sandbox/nope" >/dev/null 2>&1'
check "/distill runs the installed scripts, waits for the user and keeps human gates human" "grep -qF 'hooks/harnessoperator/distill-gather.sh' \"$CMDS/distill.md\" && grep -qF 'hooks/harnessoperator/distill-check.sh' \"$CMDS/distill.md\" && grep -qF 'Wait for the answer' \"$CMDS/distill.md\" && grep -qF 'Human gates stay human' \"$CMDS/distill.md\" && grep -qF 'public repository' \"$CMDS/distill.md\""

# --- decision log (/decision's script + the SessionStart pointer) -------------------------
DL="$REPO/scripts/decision-log.sh"
check "decision-log.sh: executable, bash -n" '[ -x "$DL" ] && bash -n "$DL"'
dp="$sandbox/dproj"; mkdir -p "$dp/sub"; git -C "$dp" init -q
dslug=$(git -C "$dp" rev-parse --show-toplevel | sed 's#[^A-Za-z0-9]#-#g'); dfile="$sandbox/.claude/checkpoints/$dslug/DECISIONS.md"
dl() { (cd "$dp/sub" && HOME="$sandbox" "$SH" "$DL" "$@"); }
check "decision-log: empty log -> next is D1, list says none yet" '[ "$(dl next)" = D1 ] && dl list | grep -q "No decisions logged yet"'
check "decision-log: path is keyed by repo root, beside checkpoints, folder 700" '[ "$(dl path)" = "$dfile" ] && [ "$(perm "$(dirname "$dfile")")" = 700 ]'
printf '# Decisions — p\nintro\n\n## D1 — 2026-11-01 — Use npm\n- **Why:** x\n- **Status:** superseded by D3 (2026-11-20)\n\n## D2 — 2026-11-02 — Keep zero deps\n- **Status:** active\n\n## D3 — 2026-11-20 — Use bun, not npm\n- **Supersedes:** D1\n- **Status:** active\n\n## D10 — 2026-11-21 — Ten\n- **Status:** Active\n' > "$dfile"
dlist=$(dl list)
check "decision-log: list shows only active entries, superseded left out" 'grep -qF -- "- D2 — 2026-11-02 — Keep zero deps" <<<"$dlist" && grep -qF -- "- D3 — 2026-11-20 — Use bun, not npm" <<<"$dlist" && ! grep -qF "Use npm" <<<"$dlist"'
check "decision-log: list counts active and superseded" 'grep -qF "3 active, 1 superseded" <<<"$dlist"'
check "decision-log: next is numeric, not alphabetic (D10 -> D11)" '[ "$(dl next)" = D11 ]'
check "decision-log: unknown subcommand -> usage, rc!=0" '! dl bogus >/dev/null 2>&1'
entry() { printf '## D? — 2026-12-16 — %s\n- **Decided by:** me\n- **Status:** active\n' "$1"; }
got=$(entry "Added one" | dl add)
check "decision-log add: numbers the entry D11 and appends it" '[ "${got%% *}" = D11 ] && grep -qF "## D11 — 2026-12-16 — Added one" "$dfile" && [ ! -e "$dfile.lock" ]'
check "decision-log add: refuses an entry without a D? heading" '! printf "## D12 — x\n" | dl add >/dev/null 2>&1'
for i in 1 2 3 4 5 6 7 8; do (entry "Racer $i" | dl add >/dev/null) & done; wait
check "decision-log add: 8 sessions at once get 8 different IDs" '[ "$(grep -cE "^## D[0-9]+ — 2026-12-16 — Racer" "$dfile")" = 8 ] && [ -z "$(grep -oE "^## D[0-9]+" "$dfile" | sort | uniq -d)" ]'
check "decision-log check: no duplicates -> rc 0" 'dl check >/dev/null'
printf '\n## D3 — 2026-12-16 — A twin\n- **Status:** active\n' >> "$dfile"
check "decision-log check: a duplicate ID is named, rc 1" '! dl check >/dev/null && dl check | grep -qF "D3"'
check "decision-log list: warns about duplicate IDs" 'dl list | grep -qF "WARNING: duplicate IDs D3"'
out=$(jq -nc --arg c "$dp" '{hook_event_name:"SessionStart",source:"startup",session_id:"dd",cwd:$c}' | run)
check "SessionStart: flags a duplicate decision ID" 'ctx "$out" | grep -qF "uses an ID twice (D3)"'
printf '# Decisions — p\nintro\n\n## D1 — 2026-11-01 — Use npm\n- **Why:** x\n- **Status:** superseded by D3 (2026-11-20)\n\n## D2 — 2026-11-02 — Keep zero deps\n- **Status:** active\n\n## D3 — 2026-11-20 — Use bun, not npm\n- **Supersedes:** D1\n- **Status:** active\n\n## D10 — 2026-11-21 — Ten\n- **Status:** Active\n' > "$dfile"
out=$(jq -nc --arg c "$dp" '{hook_event_name:"SessionStart",source:"startup",session_id:"d1",cwd:$c}' | run)
check "SessionStart startup: names the active decision count and file" 'ctx "$out" | grep -qF "3 settled decisions for this project: $dfile"'
dp2="$sandbox/dproj2"; mkdir -p "$dp2"; git -C "$dp2" init -q
out=$(jq -nc --arg c "$dp2" '{hook_event_name:"SessionStart",source:"startup",session_id:"d2",cwd:$c}' | run)
check "SessionStart startup: no checkpoint and no decisions -> silent" '[ -z "$out" ]'
check "/decision: append-only, supersede by Status line, honest Decided by" "grep -qF 'hooks/harnessoperator/decision-log.sh' \"$CMDS/decision.md\" && grep -qi 'never delete or reword an old entry' \"$CMDS/decision.md\" && grep -qF 'Decided by' \"$CMDS/decision.md\""
check "/checkpoint logs its decisions into DECISIONS.md" "grep -qF 'DECISIONS.md' \"$CMDS/checkpoint.md\""

# --- evidence gate (Stop hook) ----------------------------------------------------------
GATE="$REPO/hooks/evidence-gate.sh"
check "evidence-gate.sh: executable, bash -n" '[ -x "$GATE" ] && bash -n "$GATE"'
eg="$sandbox/gate"; mkdir -p "$eg"
# Transcript builders: a typed user message, a tool call, its result, a reply.
u()  { jq -nc --arg t "$1" '{type:"user",message:{content:$t}}'; }
tc() { jq -nc --arg n "$1" --arg c "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:$n,input:{command:$c,file_path:"/x"}}]}}';
       jq -nc '{type:"user",message:{content:[{type:"tool_result",content:"ok"}]}}'; }
say(){ jq -nc --arg t "$1" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'; }
gate() {   # transcript file -> hook output (empty = allowed to stop)
  jq -nc --arg t "$1" --argjson a "${2:-false}" '{hook_event_name:"Stop",session_id:"g",transcript_path:$t,stop_hook_active:$a}' |
    HOME="$sandbox" "$SH" "$GATE"
}
blocks() { [ "$(jq -r .decision <<<"$1" 2>/dev/null)" = block ]; }

{ u "run it"; tc Edit ""; say "Done. All tests pass."; } > "$eg/t1.jsonl"
out=$(gate "$eg/t1.jsonl"); rc=$?
check "gate: 'tests pass' with no test run -> block, rc=0" 'blocks "$out" && [ $rc -eq 0 ] && jq -r .reason <<<"$out" | grep -qF "tests pass"'
{ u "run it"; tc Edit ""; tc Bash "bash tests/test-checkpoint.sh"; say "All tests pass (104)."; } > "$eg/t2.jsonl"
check "gate: test run after the edit -> allowed" '[ -z "$(gate "$eg/t2.jsonl")" ]'
{ u "run it"; tc Bash "bash tests/run.sh"; tc Edit ""; say "Tests pass."; } > "$eg/t3.jsonl"
check "gate: test run BEFORE the last edit does not count" 'blocks "$(gate "$eg/t3.jsonl")"'
{ u "old"; tc Bash "npm test"; say "ok"; u "now"; tc Edit ""; say "Tests pass."; } > "$eg/t4.jsonl"
check "gate: evidence from an earlier turn does not count" 'blocks "$(gate "$eg/t4.jsonl")"'
{ u "ship"; say "The API is not deployed yet. Tests: UNVERIFIED, I didn'\''t run them."; } > "$eg/t5.jsonl"
check "gate: negated or UNVERIFIED claims are not claims" '[ -z "$(gate "$eg/t5.jsonl")" ]'
{ u "x"; say $'Run this:\n```\nnpm test  # all tests pass\n```\nThen `deployed` appears.'; } > "$eg/t6.jsonl"
check "gate: claims inside code are ignored" '[ -z "$(gate "$eg/t6.jsonl")" ]'
{ u "ship"; tc Bash "curl -sI https://example.test/health"; say "It is deployed and live."; } > "$eg/t7.jsonl"
check "gate: deploy claim with a curl -> allowed" '[ -z "$(gate "$eg/t7.jsonl")" ]'
{ u "merge"; tc Bash "gh pr merge 3 --squash"; say "Merged."; } > "$eg/t8.jsonl"
check "gate: merge claim with gh pr merge -> allowed" '[ -z "$(gate "$eg/t8.jsonl")" ]'
{ u "fix"; tc Edit ""; say "Fixed."; } > "$eg/t9.jsonl"
check "gate: 'fixed' with only an edit -> block" 'blocks "$(gate "$eg/t9.jsonl")"'
check "gate: second stop in a row (stop_hook_active) -> never loops" '[ -z "$(gate "$eg/t1.jsonl" true)" ]'
check "gate: HO_EVIDENCE_GATE=off -> silent" '[ -z "$(jq -nc --arg t "$eg/t1.jsonl" "{transcript_path:\$t}" | HO_EVIDENCE_GATE=off "$SH" "$GATE")" ]'
check "gate: only the reply after the last tool call is judged" '{ u "x"; say "Tests pass, I think."; tc Bash "ls"; say "Listed the folder."; } > "$eg/t10.jsonl"; [ -z "$(gate "$eg/t10.jsonl")" ]'
# Regressions from replaying 406 real turns: each of these was a false alarm once.
{ u "x"; say 'A hook that checks claims like "deployed" or “tests pass”.'; } > "$eg/r1.jsonl"
check "gate: words in quotation marks are mentioned, not claimed" '[ -z "$(gate "$eg/r1.jsonl")" ]'
{ u "x"; tc Bash "curl -sI https://example.test"; jq -nc '"{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Edit\",\"input\":{\"file_path\":\"/h/.claude/projects/p/memory/x.md\"}}]}}" | fromjson'; say "It is live."; } > "$eg/r2.jsonl"
check "gate: writing memory or docs after the check does not reset it" '[ -z "$(gate "$eg/r2.jsonl")" ]'
{ u "x"; say "The agents corrections are merged into the spreadsheet."; } > "$eg/r3.jsonl"
check "gate: data being merged is not a git claim" '[ -z "$(gate "$eg/r3.jsonl")" ]'
{ u "x"; say "PR #12 is merged."; } > "$eg/r4.jsonl"
check "gate: a PR merge claim with no git evidence still blocks" 'blocks "$(gate "$eg/r4.jsonl")"'
{ u "x"; tc Agent ""; say "PR #12 is merged and all tests pass."; } > "$eg/r5.jsonl"
check "gate: a turn that delegated to agents relays their checks" '[ -z "$(gate "$eg/r5.jsonl")" ]'
{ u "<task-notification>agent done</task-notification>"; say "Tests pass, per the agent."; } > "$eg/r6.jsonl"
check "gate: a turn opened by an agent report is a relay" '[ -z "$(gate "$eg/r6.jsonl")" ]'
{ u "x"; say "Nothing is merged or deployed."; } > "$eg/r7.jsonl"
check "gate: 'Nothing is merged or deployed' claims nothing" '[ -z "$(gate "$eg/r7.jsonl")" ]'
# The first live false alarm (2026-11-24): skills merged and installed, then called "live".
{ u "merge"; tc Bash "gh pr merge 11 --squash"; tc Bash "cmp scripts/x.sh ~/.claude/hooks/x.sh && echo INSTALLED-MATCHES";
  say "The /lesson installed on this Mac is the same as main. All three skills are now live."; } > "$eg/r8.jsonl"
check "gate: 'live' for a local install, with the installed copy checked -> allowed" '[ -z "$(gate "$eg/r8.jsonl")" ]'
{ u "x"; tc Bash "cmp a b"; say "The site is now live."; } > "$eg/r9.jsonl"
check "gate: a site called live with only a file compare -> still blocks" 'blocks "$(gate "$eg/r9.jsonl")"'
{ u "x"; tc Bash "ls"; say "It is installed and now live."; } > "$eg/r10.jsonl"
check "gate: 'installed and live' with no install or compare run -> still blocks" 'blocks "$(gate "$eg/r10.jsonl")"'
{ u "Stop hook feedback: Evidence gate: your final reply makes claims"; say "PR #11 is merged; proof was in the previous turn."; } > "$eg/r11.jsonl"
check "gate: the turn answering its own nudge is never nudged again" '[ -z "$(gate "$eg/r11.jsonl")" ]'
# The second live false alarm: a helper script written to the scratchpad after the test run.
w() { jq -nc --arg p "$1" '{type:"assistant",message:{content:[{type:"tool_use",name:"Write",input:{file_path:$p}}]}}'; }
{ u "x"; tc Bash "bash tests/run.sh"; w /private/tmp/claude-501/p/s/scratchpad/ship.sh; w /tmp/note.sh; say "All 169 tests pass."; } > "$eg/r12.jsonl"
check "gate: scratchpad and /tmp edits after the test run do not reset it" '[ -z "$(gate "$eg/r12.jsonl")" ]'
{ u "x"; tc Bash "bash tests/run.sh"; w /repo/tmp/fix.sh; say "All 169 tests pass."; } > "$eg/r13.jsonl"
check "gate: a project file in a folder named tmp still resets it" 'blocks "$(gate "$eg/r13.jsonl")"'
# The third live false alarm: "a fixed version" means pinned, not repaired.
{ u "x"; tc Edit ""; say "Tag it, so others can install a fixed version. The fixed-width table and a fixed mix stay."; } > "$eg/r14.jsonl"
check "gate: 'fixed' before a noun (a fixed version) is not a fix claim" '[ -z "$(gate "$eg/r14.jsonl")" ]'
{ u "x"; tc Edit ""; say "Pinned a fixed version, and the login bug is fixed."; } > "$eg/r15.jsonl"
check "gate: a real 'is fixed' beside a fixed version still blocks" 'blocks "$(gate "$eg/r15.jsonl")"'
echo 'not json' | HOME="$sandbox" "$SH" "$GATE" >/dev/null 2>&1; rc=$?
check "gate: garbage stdin / missing transcript -> rc=0, silent" '[ $rc -eq 0 ] && [ -z "$(gate /nonexistent.jsonl)" ]'

# --- the brief is enforced: Don't touch (brief guard) and Done means (gate) -------------
BG="$REPO/hooks/brief-guard.sh"
check "brief-guard.sh: executable, bash -n" '[ -x "$BG" ] && bash -n "$BG"'
# Inside the repo, not the temp sandbox: the gate ignores edits under /tmp and /var/folders.
bp="$REPO/.brief-test.$$"; trap 'rm -rf "$sandbox" "$bp"' EXIT; mkdir -p "$bp/data/presets" "$bp/src"; git -C "$bp" init -q
bproot=$(cd "$bp" && pwd -P); bd="$sandbox/.claude/checkpoints/$(printf '%s' "$bproot" | sed 's#[^A-Za-z0-9]#-#g')"
mkdir -p "$bd"; BRIEF="$bd/BRIEF.md"
cat > "$BRIEF" <<'EOF'
# Brief — briefproj — 2026-11-25 14:00
## Done means
- [ ] `SH=/bin/bash bash tests/run.sh -v` passes
- [ ] the form shows an error on an empty email
## Don't touch
- `data/presets.generated.js` (generated)
- `config/` and anything matching `src/*.min.js`
- production data
## Assumptions
- `src/app.js` is the entry point
EOF
bt="$sandbox/brief-t.jsonl"; printf '{"type":"user","message":{"content":"wrote %s"}}\n' "$BRIEF" > "$bt"
gp() {   # file path [transcript] -> a PreToolUse payload for an Edit
  jq -nc --arg f "$1" --arg t "${2:-$bt}" --arg c "$bp" '{hook_event_name:"PreToolUse",tool_name:"Edit",cwd:$c,transcript_path:$t,tool_input:{file_path:$f}}'
}
guard() { gp "$@" | HOME="$sandbox" "$SH" "$BG"; }   # -> hook output (empty = allowed)
denies() { [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$1" 2>/dev/null)" = deny ]; }
out=$(guard "$bp/data/presets.generated.js"); rc=$?
check "brief guard: a Don't touch file -> deny, rc=0, names it" 'denies "$out" && [ $rc -eq 0 ] && jq -r .hookSpecificOutput.permissionDecisionReason <<<"$out" | grep -qF "data/presets.generated.js"'
check "brief guard: a Don't touch folder covers files inside, even new ones" 'denies "$(guard "$bp/config/deep/new.json")"'
check "brief guard: a glob matches (src/*.min.js)" 'denies "$(guard "$bp/src/app.min.js")"'
check "brief guard: other files, and paths outside the section, are allowed" '[ -z "$(guard "$bp/src/app.js")" ] && [ -z "$(guard "$bp/data/presets/a.json")" ]'
check "brief guard: a relative file_path is read from cwd" 'denies "$(guard "data/presets.generated.js")"'
printf '{"type":"user","message":{"content":"unrelated"}}\n' > "$sandbox/other-t.jsonl"
check "brief guard: a session that never saw the brief is not bound by it" '[ -z "$(guard "$bp/data/presets.generated.js" "$sandbox/other-t.jsonl")" ]'
out=$(gp "$bp/config/x" | HO_BRIEF_GUARD=off HOME="$sandbox" "$SH" "$BG")
check "brief guard: HO_BRIEF_GUARD=off -> silent" '[ -z "$out" ]'
out=$(echo junk | HOME="$sandbox" "$SH" "$BG"); rc=$?
check "brief guard: garbage stdin -> silent, rc=0" '[ -z "$out" ] && [ $rc -eq 0 ]'
check "brief guard: no brief for the project -> silent" '[ -z "$(jq -nc "{tool_input:{file_path:\"/nowhere/x\"}}" | HOME="$sandbox" "$SH" "$BG")" ]'
# The gate: a turn that edits project code and calls the task done must run the brief's
# commands after the edit. Items without a command are not checked.
be() { jq -nc --arg p "$1" '{type:"assistant",message:{content:[{type:"tool_use",name:"Edit",input:{file_path:$p}}]}}'; }
{ cat "$bt"; be "$bp/src/app.js"; say "Done. The form now rejects an empty email."; } > "$eg/b1.jsonl"
out=$(gate "$eg/b1.jsonl")
check "gate: task called done, brief command not run -> block naming the item" 'blocks "$out" && jq -r .reason <<<"$out" | grep -qF "SH=/bin/bash bash tests/run.sh -v" && ! jq -r .reason <<<"$out" | grep -qF "empty email"'
{ cat "$bt"; be "$bp/src/app.js"; tc Bash "bash tests/run.sh 2>&1 | tail -1"; say "Done."; } > "$eg/b2.jsonl"
check "gate: the brief command ran after the edit -> allowed" '[ -z "$(gate "$eg/b2.jsonl")" ]'
{ cat "$bt"; tc Bash "bash tests/run.sh"; be "$bp/src/app.js"; say "Done."; } > "$eg/b3.jsonl"
check "gate: the brief command ran BEFORE the last edit -> block" 'blocks "$(gate "$eg/b3.jsonl")"'
{ u "go"; be "$bp/src/app.js"; say "Done."; } > "$eg/b4.jsonl"
check "gate: a session that never saw the brief is not held to it" '[ -z "$(gate "$eg/b4.jsonl")" ]'
{ cat "$bt"; be "$bp/src/app.js"; say "Changed the handler; next I wire the form."; } > "$eg/b5.jsonl"
check "gate: a turn that does not call the task done is not held to the brief" '[ -z "$(gate "$eg/b5.jsonl")" ]'

# --- done contract (/define-done, /is-done, /done: helper, SessionStart, gate) -----------
DCS="$REPO/scripts/done-contract.sh"
check "done-contract.sh: executable, bash -n" '[ -x "$DCS" ] && bash -n "$DCS"'
# Inside the repo, not the temp sandbox: the gate ignores edits under /tmp and /var/folders.
dcp="$REPO/.done-test.$$"; trap 'rm -rf "$sandbox" "$bp" "$dcp"' EXIT; mkdir -p "$dcp/sub"; git -C "$dcp" init -q
dcroot=$(cd "$dcp" && pwd -P); dcdir="$sandbox/.claude/checkpoints/$(printf '%s' "$dcroot" | sed 's#[^A-Za-z0-9]#-#g')/done"
dc() { (cd "$dcp/sub" && CLAUDE_CODE_SESSION_ID="${SID-s-1}" HOME="$sandbox" "$SH" "$DCS" "$@"); }
check "done-contract: path keyed by repo root and session id, folder 700" '[ "$(dc path)" = "$dcdir/s-1.md" ] && [ "$(perm "$dcdir")" = 700 ]'
check "done-contract: a hostile session id cannot leave the folder" '[ "$(SID=../../evil dc path)" = "$dcdir/evil.md" ]'
check "done-contract: no session id -> unknown-<date>" '[ "$(SID= dc path)" = "$dcdir/unknown-$(date +%F).md" ]'
check "done-contract: no contract -> says so, rc=0" 'dc open | grep -q "No done contract for this session"'
# The format block from /define-done, filled in: what the prompt teaches must parse.
contract_fixture() {   # status -> a contract with one met, one waived and three open criteria
  cat <<EOC
# Done — demo — 2026-12-08 21:10
- id: 3f9a1c22d0b4
- session: s-1
- folder: $dcroot
- status: $1
- target: closed
- agreed: assumed
- hope-task: -

## Goal
"make it work great on mobile"

## Done means
- [x] C1 · agent · checked · command — the test suite passes
  - check: \`bash tests/run.sh\`
  - from: rule (CLAUDE.md)
  - evidence: 2026-12-08 21:40 a1b2c3d — passed 12, failed 0
- [ ] C2 · agent · checked · command — no page scrolls sideways at 360 px
  - check: \`npx playwright test mobile.spec.js\`
  - from: user
- [-] C3 · agent · checked · command — Lighthouse mobile at least 90
  - check: \`npx lighthouse http://localhost:3000\`
  - waived: 2026-12-08 by user — "not this week"
- [ ] C4 · user · integrated · pr — the PR is merged
  - check: \`gh pr view 41\`
- [ ] C5 · external · live · url — the store approves the listing

## Offers
- [ ] C9 · agent · checked · file — not a criterion: offers sit outside Done means
## History
- 2026-12-08 21:10 — defined
EOC
}
contract_fixture open > "$dcdir/s-1.md"
dco=$(dc open)
check "done-contract: open lists only unticked criteria in Done means" '[ "$(printf "%s\n" "$dco" | grep -c "^- \[ \] C")" = 3 ] && ! grep -qE "C(1|3|9) " <<<"$dco"'
check "done-contract: open counts per owner" 'grep -qF "open: 1 agent, 1 user, 1 external" <<<"$dco"'
contract_fixture open | sed 's/^- id: .*/- id: 0000aaaa1111/' > "$dcdir/s-2.md"; contract_fixture done > "$dcdir/s-3.md"
check "done-contract: others lists another session's open contract, not a closed one, not its own" '[ "$(dc others)" = "$dcdir/s-2.md" ]'
contract_fixture open > "$dcdir/s-4.md"
check "done-contract: others skips a contract this session picked up (same id)" '[ "$(dc others)" = "$dcdir/s-2.md" ]'
rm "$dcdir/s-4.md"
check "done-contract: unknown subcommand -> usage, rc!=0" '! dc bogus >/dev/null 2>&1'
rm "$dcdir/s-2.md" "$dcdir/s-3.md"
# save/archive: the commands write the contract through the script, because Claude Code's
# Write tool refuses ~/.claude paths in headless sessions (found in the first real run).
check "done-contract: save writes stdin as this session's contract" 'SID=s-5 dc save < <(contract_fixture open) | grep -qF "saved: $dcdir/s-5.md" && cmp -s "$dcdir/s-5.md" <(contract_fixture open)'
check "done-contract: save refuses input that is not a contract and keeps the old file" '! printf "oops\n" | SID=s-5 dc save 2>/dev/null && cmp -s "$dcdir/s-5.md" <(contract_fixture open) && ! ls "$dcdir"/*.tmp.* >/dev/null 2>&1'
check "done-contract: archive moves it aside with the status set" 'SID=s-5 dc archive dropped | grep -q "archived: $dcdir/s-5-" && [ ! -f "$dcdir/s-5.md" ] && grep -q "^- status: dropped" "$dcdir"/s-5-*.md'
check "done-contract: archive refuses a status other than done or dropped" '! SID=s-5 dc archive open >/dev/null 2>&1'
rm -f "$dcdir"/s-5-*.md
# SessionStart: after a compaction, the session's own contract is named with its counts;
# at startup, an open contract of an earlier session is named, never taken over.
jq -nc --arg c "$dcp" --arg m "$full_u" '{hook_event_name:"PostCompact",trigger:"auto",session_id:"s-1",cwd:$c,compact_summary:$m}' | run >/dev/null
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"compact",session_id:"s-1",cwd:$c}' | run)
check "compact SessionStart: names this session's contract and its open counts" 'ctx "$out" | grep -qF "Definition of done for this session: $dcdir/s-1.md — 3 criteria open (1 agent, 1 user)"'
check "compact SessionStart: re-prints the open criteria word for word, not offers" 'ctx "$out" | grep -qxF -- "- C2 · agent · checked · command — no page scrolls sideways at 360 px" && ctx "$out" | grep -qxF -- "- C5 · external · live · url — the store approves the listing" && ! ctx "$out" | grep -qE "C(1|3|9) "'
# Twelve open criteria: the first ten are printed, the rest are counted.
{ contract_fixture open | sed -n '/^## Done means/q;p'; echo "## Done means"; for i in $(seq 1 12); do echo "- [ ] C$i · agent · checked · file — item $i"; done; } > "$dcdir/s-1.md"
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"compact",session_id:"s-1",cwd:$c}' | run)
check "compact SessionStart: caps the re-print at 10 with a +N more line" 'ctx "$out" | grep -qxF -- "- C10 · agent · checked · file — item 10" && ! ctx "$out" | grep -qF "item 11" && ctx "$out" | grep -qxF "+2 more in the file"'
contract_fixture open > "$dcdir/s-1.md"
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"compact",session_id:"s-9",cwd:$c}' | run)
check "compact SessionStart: another session's contract is not claimed" '! ctx "$out" | grep -qF "Definition of done for this session"'
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"startup",session_id:"s-9",cwd:$c}' | run)
check "startup SessionStart: names an earlier session's open contract, points to /is-done" 'ctx "$out" | grep -qF "Open definition of done from an earlier session in this project: $dcdir/s-1.md (3 criteria open)" && ctx "$out" | grep -qF "/is-done"'
contract_fixture done > "$dcdir/s-1.md"
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"compact",session_id:"s-1",cwd:$c}' | run)
check "compact SessionStart: a closed contract adds nothing" '! ctx "$out" | grep -qF "Definition of done"'
out=$(jq -nc --arg c "$dcp" '{hook_event_name:"SessionStart",source:"startup",session_id:"s-9",cwd:$c}' | run)
check "startup SessionStart: a closed contract adds nothing" '! ctx "$out" | grep -qF "definition of done"'
# The gate reads the session's contract by its id ("g" in gate()): an open criterion's
# command must run after the last edit; a waived one is skipped; no transcript naming needed.
contract_fixture open > "$dcdir/g.md"
{ u "go"; be "$dcp/sub/app.js"; say "Done."; } > "$eg/d1.jsonl"
out=$(gate "$eg/d1.jsonl")
check "gate: contract command not run after the edit -> block naming the criterion" 'blocks "$out" && jq -r .reason <<<"$out" | grep -qF "Contract \"Done means\": C2" && jq -r .reason <<<"$out" | grep -qF "npx playwright test mobile.spec.js"'
check "gate: a waived criterion is not enforced" '! jq -r .reason <<<"$out" | grep -qF "lighthouse"'
{ u "go"; be "$dcp/sub/app.js"; tc Bash "bash tests/run.sh"; tc Bash "npx playwright test mobile.spec.js"; tc Bash "gh pr view 41"; say "Done."; } > "$eg/d2.jsonl"
check "gate: every open contract command ran after the edit -> allowed" '[ -z "$(gate "$eg/d2.jsonl")" ]'
# v3 records-only (D49): a done claim over open criteria is written to gate.jsonl and never
# changes the answer; a closed definition, or a reply that claims nothing, writes nothing.
rm -f "$dcdir/gate.jsonl"
{ u "go"; tc Bash "ls"; say "Done."; } > "$eg/v1.jsonl"
check "v3 gate: done claim over open criteria -> recorded, not blocked" '[ -z "$(gate "$eg/v1.jsonl")" ] && [ "$(jq -c "[.claim, .open, .edited, .mode]" "$dcdir/gate.jsonl")" = "[\"Done\",[\"C2\",\"C4\",\"C5\"],false,\"record\"]" ]'
{ u "go"; tc Bash "ls"; say "The worker is still not deployed."; } > "$eg/v2.jsonl"
gate "$eg/v2.jsonl" >/dev/null
check "v3 gate: a reply that claims nothing records nothing" '[ "$(wc -l < "$dcdir/gate.jsonl" | tr -d " ")" = 1 ]'
contract_fixture done > "$dcdir/g.md"
gate "$eg/v1.jsonl" >/dev/null
check "v3 gate: a closed definition records nothing" '[ "$(wc -l < "$dcdir/gate.jsonl" | tr -d " ")" = 1 ]'
rm -f "$dcdir/gate.jsonl"
mv "$dcdir/g.md" "$dcdir/other.md"
check "gate: another session's contract is ignored" '[ -z "$(gate "$eg/d1.jsonl")" ]'
check "v3 gate: another session's contract records nothing" '[ ! -e "$dcdir/gate.jsonl" ]'
rm -f "$dcdir/other.md" "$dcdir/s-1.md"
# The prompts and the helper must agree.
for c in define-done is-done done; do
  check "/$c: uses done-contract.sh and passes \$ARGUMENTS" "grep -qF 'hooks/harnessoperator/done-contract.sh' \"$CMDS/$c.md\" && grep -qF '\$ARGUMENTS' \"$CMDS/$c.md\""
done
check "/define-done: its format block is the grammar the helper parses" "grep -qF -- '- [ ] C1 · <agent|user|external> · <step> ·' \"$CMDS/define-done.md\" && grep -qF '## Done means' \"$CMDS/define-done.md\" && grep -qF -- '- status: open' \"$CMDS/define-done.md\""
check "/define-done: at most three questions, never strengthens the goal" "grep -qF 'At most three questions' \"$CMDS/define-done.md\" && grep -qF 'Never strengthen it' \"$CMDS/define-done.md\""
check "/is-done: measures only, stops after the report" "grep -qF 'This command measures' \"$CMDS/is-done.md\" && grep -qF 'Stop after the report' \"$CMDS/is-done.md\""
check "/done: only the user runs it; force/waive/drop recorded; never 'done' with gaps" "grep -qF 'disable-model-invocation: true' \"$CMDS/done.md\" && grep -qF 'force:' \"$CMDS/done.md\" && grep -qF 'waive C<n>:' \"$CMDS/done.md\" && grep -qF 'drop:' \"$CMDS/done.md\" && grep -qF 'Never call it done' \"$CMDS/done.md\""

# --- /doctor finds, /cure fixes -------------------------------------------------------
# A real install in its own home; each case breaks one thing, doctor must name it with the
# right fix, and that fix must make the next doctor run say OK.
dh="$sandbox/dochome"; DC="$dh/.claude"; DS="$DC/settings.json"; DH="$DC/hooks/harnessoperator"
mkdir -p "$DC"; echo '{"model":"keep"}' > "$DS"; inst "$dh"
doc()  { (cd "$dh" && HOME="$dh" "$SH" "$DH/doctor.sh"); }
cure() { HOME="$dh" "$SH" "$DH/cure.sh" "$@"; }
check "install: records its checkout for /doctor and /cure" '[ "$(cat "$DH/source")" = "$REPO" ] && [ -x "$DH/doctor.sh" ] && [ -x "$DH/cure.sh" ]'
out=$(doc); rc=$?
check "doctor: a fresh install is healthy (0 fail, 0 warn), rc=0" '[ $rc -eq 0 ] && printf "%s\n" "$out" | tail -1 | grep -q "doctor: 0 fail, 0 warn"'
chmod -x "$DH/evidence-gate.sh"; out=$(doc)
check "doctor: a hook that isn't executable -> FAIL with a safe chmod fix" 'printf "%s\n" "$out" | grep -q "^FAIL hook:evidence-gate.sh" && printf "%s\n" "$out" | grep -qF "fix (safe): bash ~/.claude/hooks/harnessoperator/cure.sh chmod $DH/evidence-gate.sh"'
cure chmod "$DH/evidence-gate.sh" >/dev/null
check "cure chmod: fixes it, doctor is healthy again" '[ -x "$DH/evidence-gate.sh" ] && doc | tail -1 | grep -q "0 fail, 0 warn"'
check "cure chmod: refuses a file outside the hooks folder" '! cure chmod "$DS" 2>/dev/null && [ ! -x "$DS" ]'
jq 'del(.hooks.Stop)' "$DS" > "$DS.t" && mv "$DS.t" "$DS"; out=$(doc)
check "doctor: an unwired hook -> FAIL wiring:Stop with the safe reinstall fix" 'printf "%s\n" "$out" | grep -q "^FAIL wiring:Stop" && printf "%s\n" "$out" | grep -qF "fix (safe): bash ~/.claude/hooks/harnessoperator/cure.sh reinstall"'
cure reinstall >/dev/null 2>&1
check "cure reinstall: rewires it, keeps other settings" 'doc | tail -1 | grep -q "0 fail, 0 warn" && [ "$(jq -r .model "$DS")" = keep ]'
jq '.env = {HO_EVIDENCE_GATE: "off", KEEP: "1"} | .hooks.Stop += [{hooks: [{type: "command", command: "bash /nowhere/gone.sh"}]}]' "$DS" > "$DS.t" && mv "$DS.t" "$DS"
out=$(doc)
check "doctor: gate switched off in settings -> WARN with an ask fix" 'printf "%s\n" "$out" | grep -q "^WARN off:HO_EVIDENCE_GATE" && printf "%s\n" "$out" | grep -qF "fix (ask): bash ~/.claude/hooks/harnessoperator/cure.sh unset-env HO_EVIDENCE_GATE"'
check "doctor: a hook whose script is gone -> WARN dead-hook with an ask fix" 'printf "%s\n" "$out" | grep -q "^WARN dead-hook.*/nowhere/gone.sh" && printf "%s\n" "$out" | grep -qF "remove-hook '"'"'bash /nowhere/gone.sh'"'"'"'
cure unset-env HO_EVIDENCE_GATE >/dev/null; cure remove-hook "bash /nowhere/gone.sh" >/dev/null
check "cure unset-env + remove-hook: only those removed, settings backed up" \
  'doc | tail -1 | grep -q "0 fail, 0 warn" && [ "$(jq -r .env.KEEP "$DS")" = 1 ] && [ "$(jq "[.hooks.Stop[].hooks[]] | length" "$DS")" = 2 ] && ls "$DS".bak-harnessoperator-* >/dev/null 2>&1'
check "cure unset-env: refuses a variable that isn't HO_*" '! cure unset-env PATH 2>/dev/null'
cp "$DS" "$sandbox/ds-good"; printf '{broken' > "$DS"; out=$(doc)
check "doctor: unparseable settings.json -> FAIL with an ask restore fix" 'printf "%s\n" "$out" | grep -q "^FAIL settings" && printf "%s\n" "$out" | grep -qF "cure.sh restore-settings"'
cure restore-settings >/dev/null
check "cure restore-settings: newest valid backup back, broken file kept" 'jq empty "$DS" 2>/dev/null && ls "$DS".broken-* >/dev/null 2>&1 && doc | tail -1 | grep -q "0 fail"'
dproj="$DC/checkpoints/$(printf '%s' "$(cd "$dh" && pwd -P)" | sed 's#[^A-Za-z0-9]#-#g')"; mkdir -p "$dproj"
printf '# Brief\n' > "$dproj/BRIEF.md"; touch -t 202601010000 "$dproj/BRIEF.md"; out=$(doc)
check "doctor: a brief weeks old -> WARN with an ask archive fix" 'printf "%s\n" "$out" | grep -q "^WARN brief" && printf "%s\n" "$out" | grep -qF "archive-brief $dproj"'
cure archive-brief "$dproj" >/dev/null
check "cure archive-brief: moved aside as BRIEF-<date>.md" '[ ! -f "$dproj/BRIEF.md" ] && ls "$dproj"/BRIEF-2026-01-01_*.md >/dev/null 2>&1'
rm "$DH/source"; out=$(doc)
check "doctor: no recorded checkout -> WARN, and its fixes turn manual" 'printf "%s\n" "$out" | grep -q "^WARN source" && ! printf "%s\n" "$out" | grep -q "fix (safe): .*reinstall"'
check "cure: an unknown fix is refused, rc=1" '! cure frobnicate 2>/dev/null'
check "/doctor is read-only and points to /cure" "grep -qF 'hooks/harnessoperator/doctor.sh' \"$CMDS/doctor.md\" && grep -qi 'read-only' \"$CMDS/doctor.md\" && grep -qF '/cure' \"$CMDS/doctor.md\""
check "/cure fixes only through cure.sh, asks for ask fixes, re-checks" "grep -qF 'cure.sh' \"$CMDS/cure.md\" && grep -qi 'never through a hand edit' \"$CMDS/cure.md\" && grep -qi 'second doctor run' \"$CMDS/cure.md\""

# --- prompts agree with the hook ----------------------------------------------
check "/summary has an 'all' overview mode" "grep -q 'argument is exactly \`all\`' \"$CMDS/summary.md\""
for f in checkpoint summary; do
  check "/$f finds unpushed branches (--not --remotes)" "grep -qF -- '--not --remotes' \"$CMDS/$f.md\""
done
check "/checkpoint writes \$d/CHECKPOINT.md with the session id" "grep -qF '\$d/CHECKPOINT.md' \"$CMDS/checkpoint.md\" && grep -qF 'session: <this session' \"$CMDS/checkpoint.md\""
check "/checkpoint carries forward the previous checkpoint" "grep -qi 'carry forward' \"$CMDS/checkpoint.md\""
check "/summary reads both CHECKPOINT.md and latest.md" "grep -q 'CHECKPOINT.md' \"$CMDS/summary.md\" && grep -q 'latest.md' \"$CMDS/summary.md\""
# /try loosens style and scope, never safety: these lines are what keeps it from being a licence.
check "/try passes \$ARGUMENTS and always starts a subagent: strongest model, highest effort, own worktree, never a fork" "grep -qF '\$ARGUMENTS' \"$CMDS/try.md\" && grep -q 'model: .fable.' \"$CMDS/try.md\" && grep -q 'effort: .max.' \"$CMDS/try.md\" && grep -q 'isolation: .worktree.' \"$CMDS/try.md\" && grep -q 'Never .subagent_type: .fork' \"$CMDS/try.md\""
check "/try builds in its own worktree and never merges, deploys, publishes or sends" "grep -qF 'Stay in your worktree' \"$CMDS/try.md\" && grep -qF 'Never merge it into the user' \"$CMDS/try.md\" && grep -qF 'Never merge, deploy, publish or send' \"$CMDS/try.md\" && grep -qF 'Never suspended' \"$CMDS/try.md\""
check "/try refuses the boring answer and reports what is real and what is not" "grep -qF 'Name the boring answer, then refuse it' \"$CMDS/try.md\" && grep -qF 'Real or not' \"$CMDS/try.md\""
# /idea reuses /brief and /define-done instead of copying them, and must stop before it saves or builds.
check "/idea passes \$ARGUMENTS and reads brief.md and define-done.md fresh" "grep -qF '\$ARGUMENTS' \"$CMDS/idea.md\" && grep -qF 'commands/brief.md' \"$CMDS/idea.md\" && grep -qF 'commands/define-done.md' \"$CMDS/idea.md\" && [ -f \"$CMDS/brief.md\" ] && [ -f \"$CMDS/define-done.md\" ]"
check "/idea stops for approval and saves the definition only through done-contract.sh" "grep -qF 'Stop here and wait for the answer' \"$CMDS/idea.md\" && grep -qF 'is not approval' \"$CMDS/idea.md\" && grep -qF 'done-contract.sh save' \"$CMDS/idea.md\" && grep -qF 'Never merge, deploy, publish or send' \"$CMDS/idea.md\""
check "/plan reads the brief and the definition, and stops for approval" "grep -qF 'BRIEF.md' \"$CMDS/plan.md\" && grep -qF 'done-contract.sh path' \"$CMDS/plan.md\" && grep -qF 'Stop and wait' \"$CMDS/plan.md\" && grep -qF 'is not approval' \"$CMDS/plan.md\""
check "/plan asks for every field on every step, Needs included" "( for w in 'For the AI' 'Why:' 'Needs:' 'Check:' 'Door:' 'Covers:'; do grep -qF \"\$w\" \"$CMDS/plan.md\" || exit 1; done )"
check "/prepare refuses an unapproved plan and waits for go or start" "grep -qF 'PLAN.md' \"$CMDS/prepare.md\" && grep -qF 'not approved yet' \"$CMDS/prepare.md\" && grep -qF 'Stop and wait' \"$CMDS/prepare.md\" && grep -qF '\`go\` / \`start\`' \"$CMDS/prepare.md\""
PC="$REPO/scripts/plan-check.sh"; RUN="$REPO/scripts/plan-run.sh"; PF="$REPO/tests/fixtures"; PT=$(mktemp -d)
pc()   { "$SH" "$PC" "$@" 2>&1; }
prun() { "$SH" "$RUN" "$@"; }
mut()  { sed "$1" "$PF/plan-good.md" > "$PT/m.md"; cp "$PF/plan-contract.md" "$PT/"; pc check "$PT/m.md"; }
# A fresh copy of the swarm fixture, with its brief and definition, in its own folder; $2 is an optional sed edit.
fresh() { rm -rf "${PT:?}/$1"; mkdir -p "$PT/$1"; cp "$PF/plan-swarm-brief.md" "$PF/plan-swarm-contract.md" "$PT/$1/"; sed "${2:-s/^//}" "$PF/plan-swarm.md" > "$PT/$1/PLAN.md"; echo "$PT/$1/PLAN.md"; }
cp "$PF/plan-contract.md" "$PT/c2.md"; printf -- '- [ ] C2 · agent · checked · look — the page has a title\n' >> "$PT/c2.md"
check "plan-check: a complete plan passes, its definition read from the header" "pc check '$PF/plan-good.md' | grep -q '^plan ok'"
check "plan-check: a criterion no step covers is refused" "pc check '$PF/plan-good.md' '$PT/c2.md' | grep -q 'C2 is covered by no step'"
check "plan-check: a leaf of size L is refused" "mut 's/^- Size: S/- Size: L/' | grep -q 'Size L is too big'"
check "plan-check: a one-way door with no approver is refused" "mut 's/^- Door: two-way/- Door: one-way/' | grep -q 'names no approver'"
check "plan-check: a check that cannot fail (vague word) is refused" "mut 's/expect 1; today: 0/expect it works properly; today: 0/' | grep -q 'cannot fail'"
check "plan-check: a check with no 'today' is refused" "mut 's/; today: 0//' | grep -q 'what it shows today'"
check "plan-check: a dependency on a step that does not exist is refused" "mut 's/^- Depends on: none/- Depends on: 9/' | grep -q 'does not exist'"
check "plan-check: a missing field is named" "mut '/^- Why:/d' | grep -q 'missing \"Why\"'"
check "plan-check: needs merges and names the steps that use each" "pc needs '$PF/plan-good.md' | grep -q 'index.html.*1'"
check "plan-check: a model that does not fit the complexity is refused" "mut 's/^- Model: Sonnet 5.5/- Model: Fable 5.2/' | grep -q 'does not fit low complexity'"
check "plan-check: a step with no Complexity is refused" "mut '/^- Complexity:/d' | grep -q 'missing \"Complexity\"'"
check "plan-check: steps lists write paths and the model" "pc steps '$PF/plan-good.md' | grep -q 'index.html.sonnet'"
# The hostile review's bad plan passed the old checker; every hole in it must now be named.
check "plan-check: the review's bad plan fails with every hole named" "! pc check '$PF/plan-bad.md' >/dev/null && ( for w in 'its own parent' 'Size must be S or M' 'succeeds whatever' 'expects what it shows today' 'empty \"today:\"' 'names no path in backticks' 'status is \"banana\"' 'repeats an earlier one' 'in its last column' '\"## Goal\" is empty' 'no definition given' 'no \"- folder:'; do pc check '$PF/plan-bad.md' | grep -qF -e \"\$w\" || { echo \"  missing: \$w\"; exit 1; }; done )"
check "plan-check: a criterion covered only by a parent is refused" "pc check '$PF/plan-bad.md' '$PT/c2.md' | grep -q 'C2 is covered only by parent step 1'"
sed '/^- definition:/d' "$PF/plan-good.md" > "$PT/nd.md"
check "plan-check: no definition is a defect; --no-contract skips coverage" "pc check '$PT/nd.md' | grep -q 'no definition given' && pc check '$PT/nd.md' --no-contract | grep -q '^plan ok'"
check "plan-check: a header with no folder is refused" "mut '/^- folder:/d' | grep -qF 'no \"- folder:'"
awk '{ printf "%s\r\n", $0 }' "$PF/plan-good.md" > "$PT/crlf.md"
sed 's/^- \([A-Z][A-Za-z ]*\): /- **\1:** /' "$PF/plan-good.md" > "$PT/bold.md"
sed 's/put the single line Hello/show the label Loading… then put the single line Hello/; s/^- Check: `grep -c Hello/- Check: `grep -c correctly/' "$PF/plan-good.md" > "$PT/fp.md"
check "plan-check: CRLF, bold field names, an ellipsis and a vague word inside backticks all pass" "pc check '$PT/crlf.md' | grep -q '^plan ok' && pc check '$PT/bold.md' | grep -q '^plan ok' && pc check '$PT/fp.md' | grep -q '^plan ok'"
check "plan-check: a Covers range is named, not silently dropped" "mut 's/^- Covers: C1/- Covers: C1-C2/' | grep -q 'ranges are not read'"
check "plan-check: git commit -a in a step is refused" "mut 's/and do not add scripts/and run git commit -a, and do not add scripts/' | grep -qF 'git commit -a'"
S0="$PF/plan-swarm.md"; cp "$PF"/plan-swarm-*.md "$PT/"
check "plan-check: the swarm fixture passes against its definition" "pc check '$S0' | grep -q '^plan ok: 8 steps'"
check "plan-check: two steps writing one file with no dependency are warned about" "pc check '$S0' | grep -q 'WARN: steps 4 and 5 both write'"
sed 's/after 2.2: 0 failures; //' "$S0" > "$PT/red.md"
check "plan-check: a check that expects a failure must say when it turns green" "pc check '$PT/red.md' | grep -q '2.1: Check expects a failure'"
sed 's/^- If it fails: `git revert` this step.s own commit/- If it fails: `git checkout index.html`/' "$S0" > "$PT/undo.md"
check "plan-check: an undo by git checkout of a file other steps write is refused" "pc check '$PT/undo.md' | grep -q 'also wipes step'"
awk '/^### 2\. /{p=1} p && /^- Covers: C1$/ && !d {print; print "- Depends on: 1"; d=1; next} {print}' "$S0" > "$PT/pdep.md"
check "plan-check: a dependency written on a parent applies to its steps" "pc steps '$PT/pdep.md' | awk -F'\t' '\$1==\"2.1\"{f=(\$3==\"1\")} END{exit !f}'"
check "plan-check: needs merge one file seen from two folders, and name what a step creates" "pc needs '$S0' > '$PT/needs'; [ \"\$(grep -c 'index.html' '$PT/needs')\" = 1 ] && grep -q 'calc.js.*produced by 2.2' '$PT/needs'"
check "plan-check: models prints the one list of model names" "[ \"\$(pc models | wc -l | tr -d ' ')\" = 3 ]"
# plan-run: any number of agents may ask at once, and no step is ever handed out twice.
SP=$(fresh swarm)
check "plan-run: reads (waves, cost, ready, status, order) never create the run folder" "prun waves '$SP' >/dev/null; prun cost '$SP' >/dev/null; prun ready '$SP' >/dev/null; prun status '$SP' >/dev/null; prun order '$SP' 4 >/dev/null; [ ! -d '$PT/swarm/PLAN.run' ]"
check "plan-run: waves put a step after its dependencies" "prun waves '$SP' | awk -F'\t' '\$2==\"2.1\"{a=\$1} \$2==\"2.2\"{b=\$1} \$2==\"3\"{c=\$1} END{exit !(a<b && b<c)}'"
check "plan-run: waves keep two writers of one file apart and name the widest" "prun waves '$SP' | awk -F'\t' '\$2==\"4\"{a=\$1} \$2==\"5\"{b=\$1} END{exit !(a!=b)}' && prun waves '$SP' | grep -qx 'widest: 2'"
check "plan-run: cost counts steps per model and size, with a total" "prun cost '$SP' | grep -q '^sonnet.4.3.1\$' && prun cost '$SP' | grep -q '^total.7.6.1\$'"
SM=$(fresh size '/^#### 2\.1/,/^#### 2\.2/ s/^- Size: S/- Size: M/')
check "plan-run: ready lists in plan order (risk first), whatever the size" "[ \"\$(prun ready '$SP' | cut -f1 | tr '\n' ' ')\" = '1 2.1 ' ] && [ \"\$(prun ready '$SM' | cut -f1 | tr '\n' ' ')\" = '1 2.1 ' ]"
SD=$(fresh draft 's/^- status: approved/- status: draft/')
check "plan-run: a draft plan hands out nothing" "! prun next '$SD' a 2>/dev/null && ! prun claim '$SD' 1 a 2>/dev/null && [ ! -d '$PT/draft/PLAN.run' ]"
check "plan-run: the models filter only offers that model's steps" "[ \"\$(prun ready '$SP' sonnet | cut -f1)\" = 2.1 ]"
for a in 1 2 3 4 5 6; do prun next "$SP" "agent$a" > "$PT/swarm/n$a" & done; wait
check "plan-run: six agents asking at once get each step at most once" "[ \"\$(cat '$PT'/swarm/n? | grep -c '^[0-9]')\" = 2 ] && [ -z \"\$(cat '$PT'/swarm/n? | grep '^[0-9]' | sort | uniq -d)\" ]"
check "plan-run: a claimed step cannot be claimed again" "! prun claim '$SP' 2.1 other 2>/dev/null"
check "plan-run: claim refuses an unknown id, a parent, a path and an unfinished dependency" "! prun claim '$SP' 99 x 2>/dev/null && ! prun claim '$SP' 2 x 2>/dev/null && ! prun claim '$SP' ../x x 2>/dev/null && ! prun claim '$SP' 6 x 2>/dev/null && [ ! -e '$PT/swarm/x.claim' ]"
prun done "$SP" 2.1 ok >/dev/null; prun done "$SP" 1 "A1 verified: the probe read back 1" >/dev/null
check "plan-run: finishing a step releases its dependant" "prun ready '$SP' | cut -f1 | grep -qx 2.2"
prun claim "$SP" 2.2 a >/dev/null; prun done "$SP" 2.2 ok >/dev/null; prun claim "$SP" 3 a >/dev/null; prun done "$SP" 3 ok >/dev/null
check "plan-run: two ready steps writing one file are both listed, but only one can be claimed" "[ \"\$(prun ready '$SP' | cut -f1 | tr '\n' ' ')\" = '4 5 ' ] && prun claim '$SP' 4 a >/dev/null && ! prun claim '$SP' 5 b 2>/dev/null && ! prun ready '$SP' | cut -f1 | grep -qx 5"
prun order "$SP" 4 > "$PT/o4"
check "plan-run: order carries the folder, the criterion, the assumption, the dependencies' results, Don't touch and the rules" "grep -q '^- project folder: /srv/plan-sandbox' '$PT/o4' && grep -q '^| A1 ' '$PT/o4' && grep -q 'reloading keeps the last tip' '$PT/o4' && grep -q 'step 1: done — A1 verified' '$PT/o4' && grep -q \"^## Don't touch\" '$PT/o4' && grep -q 'Never .git commit -a' '$PT/o4' && grep -q 'Remember the last tip' '$PT/o4'"
check "plan-run: order tells a step that writes the definition where it is and how to save it" "prun order '$SP' 6 | grep -q '^- definition file: .*plan-swarm-contract.md' && prun order '$SP' 6 | grep -q 'CLAUDE_CODE_SESSION_ID=plan-swarm-contract'"
check "plan-run: order tells a step to git add a new file before committing it" "grep -q 'git add -- <paths>' '$PT/o4'"
check "plan-run: order forbids scratch files in the project folder" "grep -q 'Leave nothing untracked' '$PT/o4' && grep -q 'err.txt' '$PT/o4'"
SM=$(fresh maxcap)
check "plan-run: next --max N hands out steps until N are running, then says FULL" "[ \"\$(prun next '$SM' a1 --max 1)\" = 1 ] && [ \"\$(prun next '$SM' a2 --max 1)\" = 'FULL 1/1' ] && [ ! -d '$PT/maxcap/PLAN.run/2.1.claim' ] && [ \"\$(prun next '$SM' a2 --max 2)\" = 2.1 ] && [ \"\$(prun next '$SM' a3 --max 2)\" = WAIT ]"
check "plan-run: next --max takes a models list before it, and a finished step frees a slot" "prun done '$SM' 1 ok >/dev/null && prun done '$SM' 2.1 ok >/dev/null && [ \"\$(prun next '$SM' a4 sonnet,opus,fable --max 1)\" = 2.2 ] && [ \"\$(prun next '$SM' a5 sonnet,opus,fable --max 1)\" = WAIT ]"
check "plan-run: next --max refuses 0, text and a missing number" "! prun next '$SM' a5 --max 0 >/dev/null 2>&1 && ! prun next '$SM' a5 --max x >/dev/null 2>&1 && ! prun next '$SM' a5 --max >/dev/null 2>&1"
SN=$(fresh nocap)
check "plan-run: next without --max still has no limit" "[ \"\$(prun next '$SN' a1)\" = 1 ] && [ \"\$(prun next '$SN' a2)\" = 2.1 ]"
check "plan-run: a reader that quits early (| head) leaves no error" "[ -z \"\$(prun status '$SP' 2>&1 >/dev/null | head -c 200; prun status '$SP' 2>&1 | head -1 >/dev/null)\" ] && ! (prun status '$SP' 2>&1 | head -1) | grep -qi 'broken pipe'"
check "plan-run: order carries only its own step, its parents, and the findings its Context names" "! prun order '$SP' 5 | grep -q 'Remember the last tip' && prun order '$SP' 5 | grep -q 'Fit a 360 px' && prun order '$SP' 2.1 | grep -q 'testing it in isolation' && prun order '$SP' 5 | grep -q 'and no CSS' && ! prun order '$SP' 5 | grep -q 'No tests, no'"
check "plan-run: order of a step that does not exist fails" "! prun order '$SP' 42 >/dev/null 2>&1"
check "plan-run: release gives a step back" "prun release '$SP' 4 >/dev/null; prun ready '$SP' | cut -f1 | grep -qx 4"
SL=$(fresh ledger)
prun claim "$SL" 1 a >/dev/null; prun fail "$SL" 1 "probe returned null" >/dev/null; prun release "$SL" 1 >/dev/null; prun claim "$SL" 1 b >/dev/null; prun done "$SL" 1 ok >/dev/null
check "plan-run: the ledger has one row per event, with agent, model and attempt" "[ \"\$(awk -F'\t' '\$2==\"1\"' '$PT/ledger/PLAN.run/log.tsv' | wc -l | tr -d ' ')\" = 5 ] && tail -1 '$PT/ledger/PLAN.run/log.tsv' | awk -F'\t' '\$3==\"done\" && \$4==\"b\" && \$5==\"opus\" && \$6==2 {f=1} END{exit !f}'"
prun claim "$SL" 2.1 a >/dev/null; prun fail "$SL" 2.1 x >/dev/null; prun release "$SL" 2.1 >/dev/null; prun claim "$SL" 2.1 a >/dev/null; prun fail "$SL" 2.1 x >/dev/null
check "plan-run: a third attempt needs --force" "! prun release '$SL' 2.1 2>/dev/null && prun release '$SL' 2.1 --force >/dev/null"
check "plan-run: fail needs a claim" "! prun fail '$SL' 77 x 2>/dev/null && ! prun fail '$SL' 6 x 2>/dev/null && [ ! -e '$PT/ledger/PLAN.run/77.fail' ]"
SB=$(fresh blocked)
prun claim "$SB" 1 a >/dev/null; prun fail "$SB" 1 "storage refused" >/dev/null
for i in 2.1 2.2 3 5; do prun claim "$SB" $i a >/dev/null; prun done "$SB" $i ok >/dev/null; done
check "plan-run: a failed step ends the run with BLOCKED, not an endless WAIT" "prun next '$SB' z | grep -qF 'BLOCKED 4 6 (failed: 1; refuted: -)'"
check "plan-run: status ends with a summary and the next action" "prun status '$SB' | tail -1 | grep -q 'summary: 4 done · 0 running · 1 failed · 0 refuted · 2 todo · next: BLOCKED'"
SR=$(fresh refuted)
prun claim "$SR" 1 a >/dev/null; prun refuted "$SR" 1 "storage returns null" >/dev/null
for i in 2.1 2.2 3; do prun claim "$SR" $i a >/dev/null; prun done "$SR" $i ok >/dev/null; done
check "plan-run: a refuted spike keeps its dependants blocked, and their order says so" "! prun ready '$SR' | cut -f1 | grep -qx 4 && prun order '$SR' 4 | grep -q 'step 1: REFUTED'"
SG=$(fresh gate '/^### 1\. Spike/,/^### 2\./ s/^- Door: two-way/- Door: one-way (approver: the owner)/')
check "plan-run: a one-way door is held with GATE until approved" "[ \"\$(prun next '$SG' a)\" = 2.1 ] && [ \"\$(prun next '$SG' b)\" = 'GATE 1 the owner' ] && ! prun claim '$SG' 1 b 2>/dev/null && ! prun approve '$SG' 2.2 yes 2>/dev/null && prun approve '$SG' 1 'yes, run the probe' >/dev/null && [ \"\$(prun next '$SG' c)\" = 1 ]"
SQ=$(fresh port 's/^- Touches: none (read only; nothing in `plan-sandbox\/` changes)/- Touches: `port:8765` (write)/; s/^- Touches: `test\/calc.test.js` (write, new)/- Touches: `test\/calc.test.js` (write, new) · `port:8765` (write)/')
check "plan-run: a shared port named in Touches keeps two steps apart" "prun claim '$SQ' 1 a >/dev/null && ! prun ready '$SQ' | cut -f1 | grep -qx 2.1"
SF=$(fresh folder 's/^- Touches: none (read only; nothing in `plan-sandbox\/` changes)/- Touches: `test\/` (write)/')
check "plan-run: a folder collides with a file inside it" "prun claim '$SF' 1 a >/dev/null && ! prun ready '$SF' | cut -f1 | grep -qx 2.1"
SC=$(fresh changed)
prun claim "$SC" 1 a >/dev/null; prun done "$SC" 1 ok >/dev/null; prun claim "$SC" 2.1 a >/dev/null; prun done "$SC" 2.1 ok >/dev/null
sed -i.bak 's/^### 1\. Spike.*/### 1. A different first step/' "$SC"
check "plan-run: a changed plan is refused until rebase, which re-opens only the changed step" "prun next '$SC' a >/dev/null 2>&1; [ \$? = 5 ] && prun rebase '$SC' | grep -q 're-opened: 1\$' && prun status '$SC' | grep -q '^2\.1.*done' && prun status '$SC' | grep -q '^1	.*todo'"
SK=$(fresh lock); mkdir -p "$PT/lock/PLAN.run"; sh -c 'exit 0' & dead=$!; wait $dead; echo "$dead" > "$PT/lock/PLAN.run/.lock"
check "plan-run: a lock left by a dead process is taken over at once" "s=\$(date +%s); [ \"\$(prun next '$SK' a)\" = 1 ] && [ \$(( \$(date +%s) - s )) -le 3 ]"
mkdir -p "$PT/big"; { printf '# Plan — big\n- status: approved\n\n## Goal\n"x"\n\n## Steps\n'; i=1; while [ $i -le 60 ]; do printf '### %d. Step %d\n- Touches: `f%d.js` (write)\n- Depends on: none\n- Size: S\n- Model: Sonnet 5.5 — x\n\n' $i $i $i; i=$((i + 1)); done; } > "$PT/big/PLAN.md"
for a in $(seq 1 20); do prun next "$PT/big/PLAN.md" "ag$a" > "$PT/big/n$a" 2> "$PT/big/e$a" & done; wait
check "plan-run: twenty agents asking at once on a 60-step plan all get a step, none twice" "[ \"\$(cat '$PT'/big/n* | grep -c '^[0-9]')\" = 20 ] && [ -z \"\$(cat '$PT'/big/n* | sort | uniq -d)\" ] && ! grep -q 'could not take' '$PT'/big/e*"

# --- locks: two callers must never both hold one ------------------------------------------
# Ubuntu 26.04's mkdir exits 0 for a caller that lost the race (uutils/coreutils#13970), and
# the single rounds above missed that in half of the CI runs. So the real race runs for many
# rounds, and then once with a mkdir that always lies to the loser, which shows a lock that
# depends on mkdir at once and on every system.
LK="$PT/lk"; mkdir -p "$LK/bin" "$LK/d" "$LK/ds" "$LK/ps"; cp "$PT/big/PLAN.md" "$LK/ps/"; realmkdir=$(command -v mkdir)
printf '#!/bin/sh\ncase $1 in -*) exec "%s" "$@" ;; esac\n[ -e "$1" ] && exit 1\nsleep 0.3\n"%s" "$1" 2>/dev/null || [ -d "$1" ]\n' "$realmkdir" "$realmkdir" > "$LK/bin/mkdir"; chmod +x "$LK/bin/mkdir"
ids() { grep -oE '^## D[0-9]+' "$(dl path "$1")" | sort "${@:2}" | wc -l | tr -d ' '; }
race_dl() { for i in 1 2 3 4 5 6 7 8; do (entry "Racer $i" | dl add "$1" >/dev/null) & done; wait; }
race_run() { for a in $(seq 1 20); do prun next "$1/PLAN.md" "ag$a" > "$1/n$a" 2>&1 & done; wait; }
once() { [ "$(cat "$1"/n* | grep -c '^[0-9]')" = 20 ] && [ -z "$(cat "$1"/n* | sort | uniq -d)" ]; }
( for r in 1 2 3 4 5 6 7 8 9 10 11 12; do race_dl "$LK/d"; done ) &
( for r in 1 2 3 4 5 6; do mkdir -p "$LK/p$r"; cp "$PT/big/PLAN.md" "$LK/p$r/"; race_run "$LK/p$r"; once "$LK/p$r" || echo "$r" >> "$LK/twice"; done ) &
( PATH="$LK/bin:$PATH"; race_dl "$LK/ds"; race_run "$LK/ps" ) &
# Taking over a dead holder's lock is a race of its own: six callers count to 20 each under
# one lock while fifteen others are killed holding it. The rm here takes 0 to 0.2 s, by
# caller, so one that removes a fresh lock as if it were the dead one is caught every time.
mkdir -p "$LK/k" "$LK/slow"; echo 0 > "$LK/k/count"
printf '#!/bin/sh\ncase $1 in -rf) sleep "0.$(($$ %% 3))" ;; esac\nexec "%s" "$@"\n' "$(command -v rm)" > "$LK/slow/rm"; chmod +x "$LK/slow/rm"
holder() { PATH="$LK/slow:$PATH" "$SH" -c '. "$1"; cd "$2" || exit; for i in $(seq "$3"); do take_lock lock 600 || { echo "gave up" >> bad; exit; }
  [ -e in ] && echo "two inside" >> bad; : > in; read -r n < count; sleep 0.01; echo $((n + 1)) > count; rm -f in
  read -r mine < lock; [ "$mine" = $$ ] || echo "lock stolen" >> bad
  [ "$4" = die ] && kill -9 $$; rm -f lock; done' holder "$REPO/scripts/lock.sh" "$LK/k" "$1" "$2"; }
( for w in 1 2 3 4 5 6; do holder 20 live & done; for w in $(seq 15); do holder 1 die; done; wait ) 2>/dev/null &
# A lock held by a living process is respected however old it is; the test itself holds it.
mkdir -p "$LK/dh"; held=$(dl path "$LK/dh").lock; echo $$ > "$held"; touch -t 202601010000 "$held"
( entry "Held" | dl add "$LK/dh" > "$LK/dh/out" 2>&1; echo "rc $?" >> "$LK/dh/out" ) &
wait
check "locks: a killed holder's lock is taken over by one caller at a time" '[ "$(cat "$LK/k/count")" = 135 ] && [ ! -e "$LK/k/bad" ]' "count $(cat "$LK/k/count") of 135, $(sort "$LK/k/bad" 2>/dev/null | uniq -c | paste -sd " " -)"
check "decision-log add: without the lock it writes nothing, says so and leaves the lock" '[ -f "$held" ] && [ ! -e "$(dl path "$LK/dh")" ] && grep -q "nothing was added" "$LK/dh/out" && grep -qx "rc 1" "$LK/dh/out"' "$(cat "$LK/dh/out")"
mkdir -p "$LK/do"; old=$(dl path "$LK/do").lock; mkdir "$old"; touch -t 202601010000 "$old"
check "decision-log add: a folder lock left by an older version is taken over" '[ "$(entry Old | dl add "$LK/do" | cut -d" " -f1)" = D1 ] && [ ! -e "$old" ]'
check "decision-log add: 12 rounds of 8 sessions give 96 different IDs" '[ "$(ids "$LK/d")" = 96 ] && [ "$(ids "$LK/d" -u)" = 96 ]' "$(ids "$LK/d") entries, $(ids "$LK/d" -u) different IDs"
check "plan-run: 6 rounds of twenty agents never hand out a step twice" '[ ! -e "$LK/twice" ]' "rounds $(cat "$LK/twice" 2>/dev/null | paste -sd " " -)"
check "decision-log add: IDs differ even where mkdir tells the loser it won" '[ "$(ids "$LK/ds" -u)" = 8 ]' "$(ids "$LK/ds" -u) different IDs of 8"
check "plan-run: no step is handed out twice even where mkdir tells the loser it won" 'once "$LK/ps"' "$(cat "$LK"/ps/n* | sort | uniq -d | wc -l | tr -d ' ') steps given twice"
rm -rf "$PT"
check "/swarm runs a plan with next (never a bare claim), stops at GATE and BLOCKED, and checks writes against Touches" "grep -qF 'bash \$RUN next \"\$PLAN\"' \"$CMDS/swarm.md\" && ! grep -qF 'RUN claim' \"$CMDS/swarm.md\" && grep -qF 'GATE' \"$CMDS/swarm.md\" && grep -qF 'BLOCKED' \"$CMDS/swarm.md\" && grep -qF 'git diff --name-only' \"$CMDS/swarm.md\""
check "/prepare runs the plan through the dispatcher and reads the definition from the plan" "grep -qF 'plan-run.sh next' \"$CMDS/prepare.md\" && grep -qF 'plan-run.sh cost' \"$CMDS/prepare.md\" && grep -qF -e '- definition:' \"$CMDS/prepare.md\" && grep -qF 'produced by' \"$CMDS/prepare.md\""
check "/plan archives with cp, writes a folder header, and names shared resources and the model list" "grep -qF 'cp \"\$d/PLAN.md\"' \"$CMDS/plan.md\" && ! grep -qF 'mv \"\$d/PLAN.md\"' \"$CMDS/plan.md\" && grep -qF -e '- folder:' \"$CMDS/plan.md\" && grep -qF 'port:8765' \"$CMDS/plan.md\" && grep -qF 'plan-check.sh models' \"$CMDS/plan.md\" && grep -qF 'refuted' \"$CMDS/plan.md\""
check "/adventure, /idea, /is-done, /checkpoint and /summary know about the plan" "grep -qF 'plan-run.sh next' \"$CMDS/adventure.md\" && grep -qF '/plan' \"$CMDS/idea.md\" && grep -qF 'PLAN.run' \"$CMDS/is-done.md\" && grep -qF 'plan-run.sh status' \"$CMDS/checkpoint.md\" && grep -qF 'plan-run.sh status' \"$CMDS/summary.md\""
check "/prepare never prints secret values or does the user's items" "grep -qF 'Never print secret values' \"$CMDS/prepare.md\" && grep -qF 'Never do a \`user\` item' \"$CMDS/prepare.md\""
# /swarm and /adventure: every row of each mix table must match the swarm formula.
for mc in swarm adventure; do
  swarm_ok=1; swarm_rows=0
  while IFS='|' read -r _ n s o f _; do
    n=$((n)); s=$((s)); o=$((o)); f=$((f)); swarm_rows=$((swarm_rows+1))
    if [ "$n" -lt 7 ]; then ef=0; else ef=$(( (n+9)/10 )); fi
    w=$((n-ef)); es=$(( (4*w+3)/6 ))   # round(2w/3) in integer maths
    if [ "$s/$o/$f" != "$es/$((w-es))/$ef" ]; then
      swarm_ok=0; echo "  /$mc N=$n: table $s/$o/$f, formula $es/$((w-es))/$ef"
    fi
  done < <(grep -E '^\| [0-9]+ \|' "$CMDS/$mc.md")
  check "/$mc mix table matches its formula ($swarm_rows rows)" '[ $swarm_ok = 1 ] && [ $swarm_rows -ge 10 ]'
done
check "/swarm passes \$ARGUMENTS and pins the reviewer model" "grep -qF '\$ARGUMENTS' \"$CMDS/swarm.md\" && grep -qF 'model: \"fable\"' \"$CMDS/swarm.md\""
# /adventure reuses /try's brief instead of copying it, and keeps its safety lines.
check "/adventure passes \$ARGUMENTS, pins models, max effort, own worktrees, never a fork" "grep -qF '\$ARGUMENTS' \"$CMDS/adventure.md\" && grep -qF 'model: \"fable\"' \"$CMDS/adventure.md\" && grep -q 'effort: .max.' \"$CMDS/adventure.md\" && grep -q 'isolation: .worktree.' \"$CMDS/adventure.md\" && grep -q 'Never .subagent_type: .fork' \"$CMDS/adventure.md\""
check "/adventure pastes the try section of try.md fresh, which must exist" "grep -qF 'commands/try.md' \"$CMDS/adventure.md\" && grep -qF '# The try' \"$CMDS/adventure.md\" && grep -qx '# The try' \"$CMDS/try.md\""
check "/adventure writes a forbidden list and never merges, deploys, publishes or sends" "grep -qF 'forbidden list' \"$CMDS/adventure.md\" && grep -qF 'Nothing is merged, deployed, published or sent' \"$CMDS/adventure.md\""

for s in "In progress" "Not started" "State of the world" "Resume here"; do
  check "hook's required section '$s' is named in compact instructions" "grep -qF '$s' \"$REPO/compact/compact-instructions.md\" && grep -qF '\"$s\"' \"$HOOK\""
done

# --- checkpoint-guard.sh: decision IDs and CHECKPOINT.md ownership in code ---------
CG="$REPO/hooks/checkpoint-guard.sh"
check "checkpoint-guard.sh: executable, bash -n" '[ -x "$CG" ] && bash -n "$CG"'
gd="$sandbox/.claude/checkpoints/-guard-proj"; mkdir -p "$gd"
printf '# Decisions — p\n\n## D1 — 2026-12-01 — One\n- **Status:** active\n' > "$gd/DECISIONS.md"
gr() { HOME="$sandbox" "$SH" "$CG"; }
denied() { jq -e '.hookSpecificOutput.permissionDecision=="deny"' <<<"$1" >/dev/null 2>&1; }
gin() { jq -nc --arg t "$1" --argjson i "$2" '{hook_event_name:"PreToolUse",session_id:"gsess1",tool_name:$t,tool_input:$i}'; }
out=$(gin Edit "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,old_string:"- **Status:** active",new_string:"- **Status:** active\n\n## D2 — 2026-12-16 — Two\n- **Status:** active"}')" | gr)
check "guard: an Edit adding a numbered decision by hand is denied, names decision-log.sh add" 'denied "$out" && grep -qF "decision-log.sh add" <<<"$out" && grep -qF "D2" <<<"$out"'
out=$(gin Edit "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,old_string:"## D1 — 2026-12-01 — One\n- **Status:** active",new_string:"## D1 — 2026-12-01 — One\n- **Status:** superseded by D2 (2026-12-16)"}')" | gr)
check "guard: superseding (heading kept, Status changed) is allowed" '[ -z "$out" ]'
out=$(gin MultiEdit "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,edits:[{old_string:"x",new_string:"## D9 — d — t"}]}')" | gr)
check "guard: MultiEdit adding a heading is denied" 'denied "$out"'
out=$(gin Write "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,content:"# Decisions\n\n## D1 — 2026-12-01 — One\n- **Status:** active\n\n## D1 — 2026-12-16 — Twin\n"}')" | gr)
check "guard: a Write that duplicates an ID is denied" 'denied "$out" && grep -qF "D1" <<<"$out"'
out=$(gin Write "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,content:"# Decisions — p\n\n## D1 — 2026-12-01 — One\n- **Status:** superseded\n"}')" | gr)
check "guard: a Write keeping the same headings is allowed" '[ -z "$out" ]'
out=$(gin Bash "$(jq -nc --arg c "printf '\''## D7 — x\n'\'' >> $gd/DECISIONS.md" '{command:$c}')" | gr)
check "guard: a shell append of a numbered heading is denied" 'denied "$out"'
out=$(gin Bash "$(jq -nc --arg c "bash ~/.claude/hooks/harnessoperator/decision-log.sh add <<'\''E'\''
## D? — x
E" '{command:$c}')" | gr)
check "guard: decision-log.sh add itself is allowed" '[ -z "$out" ]'
out=$(gin Bash "$(jq -nc --arg c "grep -oE '\''^## D[0-9]+'\'' $gd/DECISIONS.md" '{command:$c}')" | gr)
check "guard: reading DECISIONS.md in the shell is allowed" '[ -z "$out" ]'
out=$(gin Edit "$(jq -nc '{file_path:"/repo/docs/DECISIONS.md",old_string:"a",new_string:"## D3 — x"}')" | gr)
check "guard: a DECISIONS.md outside ~/.claude/checkpoints is not its business" '[ -z "$out" ]'
out=$(gin Write "$(jq -nc --arg f "$gd/CHECKPOINT.md" '{file_path:$f,content:"# Checkpoint — p — d\n\n## Goal\nx"}')" | gr)
check "guard: a CHECKPOINT.md written without this session's id is denied" 'denied "$out" && grep -qF "session: gsess1" <<<"$out"'
out=$(gin Write "$(jq -nc --arg f "$gd/CHECKPOINT.md" '{file_path:$f,content:"# Checkpoint — p — d\nsession: gsess1\n\n## Goal\nx"}')" | gr)
check "guard: a CHECKPOINT.md with this session's id is allowed" '[ -z "$out" ]'
out=$(gin Write "$(jq -nc --arg f "$gd/CHECKPOINT.md" '{file_path:$f,content:"# C\nsession: gsess12\n"}')" | gr)
check "guard: another id that only starts like this one is denied" 'denied "$out"'
out=$(printf 'not json' | gr; echo "rc=$?")
check "guard: garbage stdin -> rc=0, no output" '[ "$out" = "rc=0" ]'
out=$(gin Edit "$(jq -nc --arg f "$gd/DECISIONS.md" '{file_path:$f,old_string:"a",new_string:"## D5 — x"}')" | HO_CHECKPOINT_GUARD=off HOME="$sandbox" "$SH" "$CG")
check "guard: HO_CHECKPOINT_GUARD=off disables it" '[ -z "$out" ]'

# --- checkpoint-own.sh: only this session's files reach /summary and /checkpoint ------
CO="$REPO/scripts/checkpoint-own.sh"
check "checkpoint-own.sh: executable, bash -n" '[ -x "$CO" ] && bash -n "$CO"'
od="$sandbox/ownrepo"; mkdir -p "$od"; git -C "$od" init -q
oslug=$(git -C "$od" rev-parse --show-toplevel | sed 's#[^A-Za-z0-9]#-#g'); of="$sandbox/.claude/checkpoints/$oslug"; mkdir -p "$of"
printf '# Checkpoint — x\nsession: theirs99\n\n## Goal\nTHEIR WORK\n' > "$of/CHECKPOINT.md"
printf '# Checkpoint — x\nsession: mine1234 · trigger: auto\n\nMY SUMMARY\n' > "$of/2026-12-16_100000_mine1234.md"
printf '# Checkpoint — x\nsession: theirs99 · trigger: auto\n\nTHEIR SUMMARY\n' > "$of/latest.md"
co() { (cd "$od" && HOME="$sandbox" CLAUDE_CODE_SESSION_ID="$1" "$SH" "$CO" ${2:+"$2"}); }
out=$(co mine1234 --print)
check "own: another session's CHECKPOINT.md and latest.md are listed as other, never printed" 'grep -qF "other: theirs99 $of/CHECKPOINT.md" <<<"$out" && grep -qF "other: theirs99 $of/latest.md" <<<"$out" && ! grep -q "THEIR" <<<"$out"'
check "own: this session's newest dated summary is printed when latest.md is someone else's" 'grep -qF "own: $of/2026-12-16_100000_mine1234.md" <<<"$out" && grep -q "MY SUMMARY" <<<"$out"'
printf '# Checkpoint — x\nsession: mine1234\n\n## Goal\nMY CHECKPOINT\n' > "$of/CHECKPOINT.md"
out=$(co mine1234 --print)
check "own: this session's CHECKPOINT.md is printed" 'grep -qF "own: $of/CHECKPOINT.md" <<<"$out" && grep -q "MY CHECKPOINT" <<<"$out"'
printf '# Checkpoint — x\n\n## Goal\nOLD\n' > "$of/CHECKPOINT.md"
out=$(co mine1234 --print)
check "own: a CHECKPOINT.md with no session line is unattributed, not printed" 'grep -qF "unattributed: $of/CHECKPOINT.md" <<<"$out" && ! grep -q "OLD" <<<"$out"'
rm -f "$of"/*.md; out=$(co mine1234)
check "own: nothing of this session -> says so" 'grep -qx "own: none" <<<"$out"'
check "/checkpoint and /summary read their sources through checkpoint-own.sh" "grep -qF 'checkpoint-own.sh --print' \"$CMDS/checkpoint.md\" && grep -qF 'checkpoint-own.sh --print' \"$CMDS/summary.md\""

# --- context-watch.sh: asks once per crossing, re-arms after a compaction ------
CW="$REPO/hooks/context-watch.sh"
check "context-watch.sh: executable, bash -n" '[ -x "$CW" ] && bash -n "$CW"'
cwt="$sandbox/cw.jsonl"
usage() { printf '{"type":"assistant","message":{"usage":{"input_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":0}}}\n' "$1" "$2" >> "$cwt"; }
cw() { jq -nc --arg t "$cwt" '{hook_event_name:"Stop",session_id:"cw1",transcript_path:$t,stop_hook_active:false}' | HOME="$sandbox" "$SH" "$CW"; }
: > "$cwt"; usage 1000 100000; out=$(cw)
check "context-watch: under the mark -> silent" '[ -z "$out" ]'
usage 2000 260000
printf '{"type":"assistant","isSidechain":true,"message":{"usage":{"input_tokens":1,"cache_read_input_tokens":1}}}\n' >> "$cwt"
out=$(cw)
check "context-watch: over the mark -> blocks once with the checkpoint steps (sidechain ignored)" 'jq -e ".decision==\"block\" and (.reason|test(\"262k\")) and (.reason|test(\"checkpoint.md steps 1 to 5\"))" <<<"$out" >/dev/null'
out=$(cw)
check "context-watch: same crossing again -> silent" '[ -z "$out" ]'
usage 1000 50000; out=$(cw); usage 1000 270000; out2=$(cw)
check "context-watch: after a compaction the next crossing asks again" '[ -z "$out" ] && jq -e ".decision==\"block\"" <<<"$out2" >/dev/null'
out=$(echo 'not json' | HOME="$sandbox" "$SH" "$CW"; echo "rc=$?")
check "context-watch: garbage stdin -> rc=0, no output" '[ "$out" = "rc=0" ]'
out=$(HO_CHECKPOINT_AT=999999999 cw)
check "context-watch: HO_CHECKPOINT_AT raises the mark" '[ -z "$out" ]'

# --- router.sh (/router: Agentic Knowledge Routers) ----------------------------
# The demo router is a real one (six of this repo's own skills), so it must pass its own
# check and evals; the broken copy below proves each refusal fires.
RT="$REPO/scripts/router.sh"; RD="$REPO/tests/fixtures/router-demo"
rt() { ( cd "${rtcwd:-$sandbox}" && HOME="$sandbox" HO_ROUTERS_DIR="$sandbox/routers" "$SH" "$RT" "$@" 2>&1 ); }
check "router.sh: executable, bash -n" '[ -x "$RT" ] && bash -n "$RT"'
mkdir -p "$sandbox/routers"; cp -R "$RD" "$sandbox/routers/demo"
out=$(rt list)
check "router list: the router, what it holds, when to consult it, what it is not for" 'grep -qF "demo (6 cards): The six" <<<"$out" && grep -qF "consult when:" <<<"$out" && grep -qF "not for:" <<<"$out"'
out=$(rt check demo); rc=$?
check "router check: the demo router has no FAIL and no WARN" '[ $rc -eq 0 ] && grep -qF "6 cards, 0 FAIL, 0 WARN" <<<"$out"'
out=$(rt eval demo); rc=$?
check "router eval: every need finds its card" '[ $rc -eq 0 ] && grep -qF "10/10 pass" <<<"$out"'
out=$(rt find demo "it keeps reopening the question of which database we picked")
check "router find: a recognised situation votes; the card shows use when, not when and its instead" 'grep -qF "Situations: repeating" <<<"$out" && grep -q "^1\. decision" <<<"$out" && grep -qF "(instead: lesson)" <<<"$out" && grep -qF "open: commands/decision.md" <<<"$out"'
out=$(rt find demo "anything" --route resuming -n 1)
check "router find --route: the chosen situation decides; -n limits the shortlist" 'grep -q "^1\. summary" <<<"$out" && ! grep -q "^2\. " <<<"$out"'
out=$(rt find demo "x" --route nope)
check "router find --route: an unknown situation is named, not ignored" 'grep -qF "No situation named nope" <<<"$out"'
out=$(rt find demo "quantum zebra")
check "router find: nothing fits -> says so and forces no card" 'grep -qF "do not force a card" <<<"$out" && ! grep -q "^1\. " <<<"$out"'
out=$(rt routes demo)
check "router routes: one line per situation, then how to use them" 'grep -q "^stopping	about to stop" <<<"$out" && grep -qF -- "--route id,id" <<<"$out"'
check "router browse: shelves, then one shelf's cards" 'rt browse demo | grep -qF "rules (3)" && rt browse demo state | grep -q "^summary — " && ! rt browse demo state | grep -q "^lesson"'
check "router show: one whole card; an unknown id -> rc!=0" 'rt show demo lesson | grep -qF "\"id\": \"lesson\"" && ! rt show demo nope >/dev/null'
mkdir -p "$sandbox/routers/bad"; cp "$RD/router.json" "$sandbox/routers/bad/"
jq -c 'if .id=="lesson" then .what="Helps with various things." elif .id=="decision" then .not_when=[{when:"x",instead:"nope"}] elif .id=="distill" then .asks[0]="should I compact now" elif .id=="summary" then .asks[0]="zzz qqq vvv" else . end' "$RD/cards.jsonl" > "$sandbox/routers/bad/cards.jsonl"
jq -c 'if .id=="stopping" then .cards += ["ghost"] else . end' "$RD/routes.jsonl" > "$sandbox/routers/bad/routes.jsonl"
echo '{"need":"is it safe to compact now","must":["lesson"],"never":["compact-check"]}' > "$sandbox/routers/bad/evals.jsonl"
out=$(rt check bad); rc=$?
check "router check: a short, vague what and a dead instead each fail or warn" '[ $rc -ne 0 ] && grep -qF "lesson: what is 26 characters" <<<"$out" && grep -qF "vague words (helps with, things, various)" <<<"$out" && grep -qF "points to \"nope\"" <<<"$out"'
check "router check: an ask on two cards, and an ask its own card cannot answer, fail" 'grep -qF "ask \"should i compact now\" is on 2 cards" <<<"$out" && grep -qF "summary: ask \"zzz qqq vvv\" shares no word with the rest of its card" <<<"$out"'
check "router check: a situation naming a missing card fails; too few evals warn" 'grep -qF "route stopping: names cards that do not exist: ghost" <<<"$out" && grep -qF "WARN 1 evals" <<<"$out"'
out=$(rt eval bad); rc=$?
check "router eval: a missing must and a shown never fail, with what came back" '[ $rc -ne 0 ] && grep -qF "missing: lesson" <<<"$out" && grep -qF "must never show: compact-check" <<<"$out" && grep -qF "0/1 pass" <<<"$out"'
check "router check: no holdout and no eval that names routes each warn" 'rt check bad | grep -qF "WARN no holdout.jsonl" && rt check bad | grep -qF "WARN no eval names routes"'
out=$(rt eval demo --holdout); rc=$?
check "router eval --holdout: reports the number, says not to fix against it, never fails; no file -> rc!=0" '[ $rc -eq 0 ] && grep -q "^holdout demo: [0-9]*/6 pass" <<<"$out" && grep -qF "Do not fix the router against these needs" <<<"$out" && ! rt eval bad --holdout >/dev/null'
# A guessed situation can be wrong, so its never list only moves a card down; a chosen one removes it.
mkdir -p "$sandbox/routers/nv"; cp "$RD/router.json" "$RD/cards.jsonl" "$RD/evals.jsonl" "$sandbox/routers/nv/"
jq -c 'if .id=="stopping" then .cards=["checkpoint","compact-check"] | .never=["summary"] else . end' "$RD/routes.jsonl" > "$sandbox/routers/nv/routes.jsonl"
nvneed="before I stop, a summary of all the work done and what is unfinished"
out=$(rt find nv "$nvneed")
check "router find: a guessed situation keeps its never card and warns on it" 'grep -q "^[0-9]\. summary " <<<"$out" && grep -qF "warning: a guessed situation lists this card under never" <<<"$out"'
out=$(rt find nv "$nvneed" --route stopping)
check "router find --route: a chosen situation removes its never card and names it" '! grep -q "^[0-9]\. summary " <<<"$out" && grep -qF "must not be used here" <<<"$out"'
# The ask test runs the path find uses: a situation that fires on everything and pushes a card out is named.
mkdir -p "$sandbox/routers/wide"; cp "$RD/router.json" "$RD/cards.jsonl" "$RD/evals.jsonl" "$sandbox/routers/wide/"
{ cat "$RD/routes.jsonl"; jq -nc 'range(0;17) | {id:"r\(.)",label:"filler",cards:["lesson"],words:["zzzz\(.)"]}'; echo '{"id":"wide","label":"fires on everything","cards":["distill"],"pattern":"[a-z]","weight":3}'; } > "$sandbox/routers/wide/routes.jsonl"
out=$(HO_ROUTER_TOP=1 rt check wide); rc=$?
check "router check: an ask a guessed situation pushes out of the shortlist fails, naming the situation" '[ $rc -ne 0 ] && grep -qF "lesson: ask \"I keep correcting the same mistake\" finds distill" <<<"$out" && grep -qF "after the situations wide fired on it" <<<"$out"'
check "router check: a situation that fires on most asks, and one longer than the shortlist, warn" 'grep -qF "route wide: its words fire on 18 of 18 asks" <<<"$out" && grep -qF "route stopping: lists 3 cards, more than the shortlist of 1" <<<"$out"'
# A chosen situation must not fill every place: the closest card by words keeps the last one.
out=$(rt find demo "I keep correcting the same mistake" --route stopping -n 2)
check "router find --route: the closest card by words keeps the last place of the shortlist" 'grep -q "^1\. checkpoint " <<<"$out" && grep -q "^2\. lesson " <<<"$out"'
check "router find: says the match is weak when no situation fired and the closest card covers little of the need" 'rt find demo "fix the null pointer in my python script" | grep -q "^Weak match" && ! rt find demo "I have to stop for today and want to pick this up tomorrow" | grep -q "^Weak match"'
check "router find: an unknown option and an unknown situation fail; spaces after the comma in --route are fine" '! rt find demo "x" --rout stopping >/dev/null 2>&1 && ! rt find demo "x" --route nope >/dev/null && rt find demo "x" --route "stopping, resuming" | grep -qF "Situations: stopping, resuming"'
mkdir -p "$sandbox/routers/rx" "$sandbox/routers/gr"; cp "$RD"/*.json* "$sandbox/routers/rx/"; cp "$RD"/*.json* "$sandbox/routers/gr/"
echo '{"id":"broken","label":"x","cards":["lesson"],"pattern":"("}' >> "$sandbox/routers/rx/routes.jsonl"
check "router: a pattern that is not a regular expression stops with the situation named" '! rt find rx "anything" >/dev/null 2>&1 && rt check rx 2>&1 | grep -q "not a valid regular expression: broken"'
echo '{"need":"save the work","must":["checkpoint"],"routes":["nope"]}' >> "$sandbox/routers/gr/evals.jsonl"
check "router eval: a need that names a situation the router does not have fails" '! rt eval gr >/dev/null && rt eval gr | grep -qF "names situations that do not exist: nope"'
echo 'not json' >> "$sandbox/routers/bad/cards.jsonl"
check "router: a line that is not JSON stops it; no router of that name -> rc!=0" '! rt check bad >/dev/null && rt check bad | grep -qF "not one JSON object per line" && ! rt find nope x >/dev/null'
mkdir -p "$sandbox/rproj/.claude/routers"; cp -R "$RD" "$sandbox/rproj/.claude/routers/local"
check "router list: a project's own routers are found beside the user's" 'rtcwd="$sandbox/rproj" rt list | grep -qF "local (6 cards)" && ! rt list | grep -qF "local (6 cards)"'
check "/router runs the installed script, chooses by use when, and never forces a card" "grep -qF 'hooks/harnessoperator/router.sh' \"$CMDS/router.md\" && grep -qF 'never by rank' \"$CMDS/router.md\" && grep -qF 'A forced card is worse than no card' \"$CMDS/router.md\" && grep -qF 'fix the card or the situation, not the expectation' \"$CMDS/router.md\""

echo; echo "passed $pass, failed $fail"
[ $fail -eq 0 ]
