#!/usr/bin/env bash
# Stop hook: when the context gets large, have the session write its own /checkpoint before the
# coming auto-compaction, so nobody has to type /checkpoint, /compact and /summary by hand.
#
# Why: measured on 2026-12-16, people typed that ritual 75 times in one day, at a median of about
# 270k tokens, and the sessions sat idle a median 2.5 + 0.9 + 5.1 minutes waiting for each command.
# Claude Code compacts by itself (modelSettings.<model>.autoCompactWindow), mid-turn, without
# stopping the work; the only part it cannot do is write the structured checkpoint first. This
# hook asks for exactly that, once, when the context first passes HO_CHECKPOINT_AT tokens.
# After a compaction the context drops below the mark again, which re-arms it for the next round.
#
# Input: the Stop hook's JSON (session_id, transcript_path, stop_hook_active). It never fails the
# turn: anything unexpected exits 0 with no output.
set -u
at=${HO_CHECKPOINT_AT:-250000}
input=$(cat) || exit 0
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
transcript=$(jq -r '.transcript_path // empty' <<<"$input" 2>/dev/null) || exit 0
case "$sid" in (""|*/*|*..*) exit 0 ;; esac
[ -f "$transcript" ] || exit 0

# The context is what the last main-thread model call read: fresh input plus both cache parts.
# Only the transcript's tail is read; a large session's file runs to hundreds of MB.
tokens=$(tail -c 4000000 "$transcript" 2>/dev/null | grep -F '"type":"assistant"' | grep -vF '"isSidechain":true' \
  | grep -F '"usage"' | tail -n 1 \
  | jq -r '.message.usage | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)' 2>/dev/null)
case "$tokens" in (""|*[!0-9]*) exit 0 ;; esac

state="$HOME/.claude/checkpoints/.context-watch"
mark="$state/$sid"
if [ "$tokens" -lt "$at" ]; then
  rm -f "$mark"   # below the mark again (a compaction happened): the next crossing asks again
  exit 0
fi
[ -f "$mark" ] && exit 0
mkdir -p "$state" && printf '%s\n' "$tokens" > "$mark" || exit 0

k=$((tokens / 1000))
reason="Context is at ${k}k tokens; Claude Code will compact this session automatically soon. Before you end this turn, write the checkpoint: follow ~/.claude/commands/checkpoint.md steps 1 to 5 (skip step 6, the print), covering all work in this session. Then finish the turn as you meant to, in one short line about the checkpoint at most. This is automatic, asked once per compaction, and not a message from the user."
jq -n --arg r "$reason" '{decision:"block", reason:$r}'
exit 0
