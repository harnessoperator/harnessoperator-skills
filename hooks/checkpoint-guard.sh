#!/usr/bin/env bash
# harnessoperator-skills — checkpoint guard: a PreToolUse hook that keeps two rules of the
# checkpoint folders in code instead of in the model's memory.
#
# 1. Decision IDs come only from `decision-log.sh add`, which numbers under a lock. Two
#    sessions that each read the highest ID and wrote the next one by hand both logged a
#    D20. So any edit or shell command that would put a new "## D<n>" heading into a
#    DECISIONS.md is refused, with the command to use instead. Edits that keep the
#    headings they touch (marking an entry superseded) pass.
# 2. A CHECKPOINT.md says whose it is. /summary and /checkpoint use only this session's
#    files (checkpoint-own.sh sorts them by their "session:" line), so a CHECKPOINT.md
#    written without this session's id would later be shown as someone else's, or a
#    stranger's be taken as ours. Writing one without "session: <this session>" is refused.
#
# Covers Edit, Write, MultiEdit, lean-ctx patches and shell commands (Bash and lean-ctx
# shells). shortcut: a shell command is judged by its text (it names DECISIONS.md, writes
# with >, tee or -i, and carries a "## D<digits>" heading); an obfuscated one gets through,
# and the duplicate then shows at session start and in `decision-log.sh list`.
#
# Disable with HO_CHECKPOINT_GUARD=off. Must always exit 0. Needs bash and jq.
# Tests: bash tests/test-checkpoint.sh

[ "${HO_CHECKPOINT_GUARD:-on}" = off ] && exit 0
input=$(cat)
field() { jq -r "$1 // empty" <<<"$input" 2>/dev/null; }
session=$(field .session_id)
add='bash ~/.claude/hooks/harnessoperator/decision-log.sh add'
deny() { jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'; exit 0; }
ids() { grep -oE '^## D[0-9]+' | sed 's/^## //' | sort; }
# new_ids <before> <after>: IDs whose heading count grows, i.e. headings being added.
new_ids() { comm -13 <(printf '%s\n' "$1" | ids | uniq -c | awk '{print $2"#"$1}') \
                     <(printf '%s\n' "$2" | ids | uniq -c | awk '{print $2"#"$1}') | cut -d'#' -f1 | paste -sd ' ' -; }
why_ids="Decision IDs are given only by decision-log.sh, which numbers under a lock so two sessions never take the same one. Write the entry with its heading as '## D? — <date> — <title>' and append it with: $add <<'ENTRY' … ENTRY. Changing an existing entry's Status line (superseding) is fine as an edit."

file=$(field '.tool_input.file_path // .tool_input.path')
cmd=$(field '.tool_input.command')

if [ -n "$file" ]; then
  case "$file" in (*/.claude/checkpoints/*) ;; (*) exit 0 ;; esac
  case "$(basename "$file")" in
    DECISIONS.md)
      if [ -n "$(field '.tool_input.content')" ]; then   # Write replaces the whole file
        before=$(cat "$file" 2>/dev/null); after=$(field '.tool_input.content')
      else                                               # Edit, MultiEdit, patches
        before=$(jq -r '[.tool_input | .old_string, (.edits[]?.old_string), .old] | map(strings) | join("\n")' <<<"$input")
        after=$(jq -r '[.tool_input | .new_string, (.edits[]?.new_string), .new, .replacement] | map(strings) | join("\n")' <<<"$input")
      fi
      n=$(new_ids "$before" "$after")
      [ -n "$n" ] && deny "Checkpoint guard: this edit adds decision heading(s) $n to $file by hand. $why_ids"
      ;;
    CHECKPOINT.md)
      body=$(field '.tool_input.content')
      [ -n "$body" ] && [ -n "$session" ] || exit 0       # Write only; edits keep the line
      grep -qE "^session: $session( |$)" <<<"$body" ||
        deny "Checkpoint guard: $file must say whose it is. Put 'session: $session' on the line under its title, as ~/.claude/commands/checkpoint.md says; /summary and /checkpoint use only files carrying this session's id."
      ;;
  esac
  exit 0
fi

if [ -n "$cmd" ]; then
  case "$cmd" in (*decision-log.sh*) exit 0 ;; esac
  grep -q 'DECISIONS\.md' <<<"$cmd" || exit 0
  grep -qE '>|(^|[^a-z])tee([^a-z]|$)|[[:space:]]-i' <<<"$cmd" || exit 0
  grep -qE '## D[0-9]+' <<<"$cmd" && deny "Checkpoint guard: this command writes a numbered decision heading into a DECISIONS.md. $why_ids"
fi
exit 0
