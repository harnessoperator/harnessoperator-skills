---
description: Write a durable work checkpoint (done / in progress / not started) to disk before compacting
argument-hint: "[optional focus, e.g. 'only the billing work']"
---

Write a checkpoint of the work in this session so a fresh context can resume with zero re-discovery. Cover ALL of it; if a focus is given here, put that first and in more detail: $ARGUMENTS

Steps:

1. **Locate.** Run this from the session's working directory. It gives the folder and the timestamp:
   `d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh); echo "$d"; date '+%F %H:%M'`
   **One folder per session:** once a session has a checkpoint folder, it is read back from `~/.claude/checkpoints/.sessions/`, whatever the working directory is now, so a session that moved between worktrees or projects keeps one folder. In a git repo the folder is the repo's, shared by every session on that project, and gets pinned. Outside a repo each session gets a folder of its own (`…--session-<id>`), because sessions opened in the same unrelated folder must never mix their checkpoints.
   **Umbrella folder:** if no folder is pinned yet and the working directory is not a git repo but holds several projects, and this session's work was in one of them, run the line from inside that project instead (`cd <project> && …`). The compact hook files umbrella sessions the same way, under the project touched most, so both kinds of checkpoint land together.
2. **Carry forward this session's work only.** Get the sources from `bash ~/.claude/hooks/harnessoperator/checkpoint-own.sh --print`: it sorts the folder's files by their `session:` line and prints only this session's. Keep every item in them that is still true, so older Done items don't vanish after a compact. Don't open the files it lists as `other:` (a repo's folder is shared by every session on it), nor `unattributed:` ones unless this conversation or its compact summary shows this session wrote it: name each in one line under State of the world (`Other session <id8>: <path>`). The one exception is the user asking to resume that work. If `$d/BRIEF.md` is this task's brief (`/brief`), take the Goal from it, with its focus and its "Done means" checks.
3. **Verify** every repo touched. Report what IS, not what was planned:
   `git status -sb; git branch -vv; git log --oneline -15 --all --decorate; git log --branches --not --remotes --oneline; git worktree list`
   The `--not --remotes` line is the one that shows unpushed branches without an upstream. Also check deploy and health state where relevant. Mark anything unchecked `UNVERIFIED`.
   If `$d/PLAN.run/` exists, a plan is being run: put the output of `bash ~/.claude/hooks/harnessoperator/plan-run.sh status "$d/PLAN.md"` under State of the world, and make its next action step 1 of Resume here, so a compaction mid-run does not lose the coordinator's place.
4. **Archive, then write.** Move the previous checkpoint aside, named by when it was written, so every earlier state stays on disk:
   `[ -f "$d/CHECKPOINT.md" ] && mv "$d/CHECKPOINT.md" "$d/CHECKPOINT-$(date -r "$d/CHECKPOINT.md" +%F_%H%M%S).md"`
   Then write a fresh `$d/CHECKPOINT.md`, with `session: <the value of $CLAUDE_CODE_SESSION_ID>` on the line under its title. The checkpoint guard refuses a `CHECKPOINT.md` without it. Keep `## History` at the bottom, with one line per checkpoint: `- <YYYY-MM-DD HH:MM> — <one-line state>`.
5. **Log decisions.** For each item under "Decisions made" that isn't in `$d/DECISIONS.md` yet, record it the way `~/.claude/commands/decision.md` says: same format, numbered by `decision-log.sh add` (never by hand), supersede instead of rewriting. Only real choices go in, not tasks. The checkpoint gets replaced next time; the log is what keeps a decision.
6. **Print** its path and a 5-line summary. Skip this when /summary called you, since it presents the result itself.

Rules:
- Exact paths, branch names, commit SHAs, PR URLs, versions and commands. No vague words ("mostly", "should work").
- Never print secret values.
- Never save it inside a repo.
- `<project>` in the title means the folder name of the session's working directory, or the main repo touched.

Structure:

# Checkpoint — <project> — <YYYY-MM-DD HH:MM>
session: <this session's id>

## Goal
The user's original ask, in their words, plus any scope changes they made since.

## Done (verified)
Per item: what, where (files / branch / commit / PR / deployed version), how it was verified (test, curl, screenshot, browser walk).

## In progress
Per item: what exists so far, exact stopping point, the very next command or edit, known blockers.

## Not started
Everything asked for or agreed but untouched, in priority order.

## Decisions made
Choice + why + who decided (user vs me). Include options rejected so they aren't re-litigated.

## User feedback & corrections this session
Anything the user corrected or insisted on; candidates for memory.

## Gotchas found
Traps, failed approaches, misleading errors, environment quirks — what NOT to try again.

## State of the world
Repos/branches/worktrees (clean/dirty, pushed/unpushed), open PRs, running servers/ports, background jobs, scheduled tasks, deployed vs local versions, temp files worth keeping.

## Resume here
Numbered first 3 steps for the next session, and which files to read first.

## Open questions for the user

## History
