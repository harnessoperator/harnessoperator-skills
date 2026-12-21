---
description: Show a detailed summary of all work (done / in progress / not started) from the latest checkpoint; writes one first if none exists
argument-hint: "[all | optional focus, e.g. 'only the billing work']"
---

Show me a detailed summary of all the work done here: what is done, what is in progress and what is not started yet. $ARGUMENTS

**If the argument is exactly `all`:** do not run the steps below. Give an overview of every project instead:
1. `ls -lt ~/.claude/checkpoints/*/CHECKPOINT.md ~/.claude/checkpoints/*/latest.md 2>/dev/null`
   For each project folder, take whichever of its two files is newer.
2. Read each chosen file, but only its In progress, Not started and Resume here sections, plus any `INCOMPLETE` line.
3. Present one table, newest first: `| project | checkpoint (age) | in progress | next step |`. The project is the folder name with the shared home-directory prefix dropped (for example `-Users-alice-code-api` becomes `api`). Keep each cell to one short line, and write "—" when there is nothing.
4. Below the table, list the projects with open work, each with its file path. Skip the git re-checks, since this is an overview. Then stop.

Otherwise:

Steps:

1. **Locate.** From the session's working directory:
   `d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh); ls -lt "$d"/CHECKPOINT.md "$d"/latest.md 2>/dev/null; ls ~/.claude/checkpoints/.sessions/$CLAUDE_CODE_SESSION_ID 2>/dev/null`
   **Pinned folder:** if the last command printed a pin file, `$d` is this session's folder: use it and skip the umbrella rule, even after the working directory moved.
   **Umbrella folder:** if nothing is pinned and the working directory is not a git repo, `$d` is this session's own folder, and its projects' checkpoints live in folders named `<folder-slug>-<project>` (`u=~/.claude/checkpoints/$(pwd -P | sed 's#[^A-Za-z0-9]#-#g')`; the `$u--session-*` ones belong to other sessions opened here, not to projects). If this session worked in one project, use that folder as `$d`. If the user named a project, use its folder. If `$d` has a checkpoint, use it. Otherwise list `ls -dt "$u"-*/ | grep -v -- --session-` and do the `all` overview restricted to those folders, then stop.

2. **No checkpoint (neither file exists):** read `~/.claude/commands/checkpoint.md` and follow it exactly, but skip its step 6 (the print). Then go to step 4 using the file it wrote.

3. **A checkpoint exists:** get it from `bash ~/.claude/hooks/harnessoperator/checkpoint-own.sh --print`, which prints only this session's files and names the rest. Don't open the files it lists as `other:` unless the user asked to resume that work, nor `unattributed:` ones unless this conversation or its compact summary shows this session wrote it.
   - Use `CHECKPOINT.md` as the backbone, since it is structured and verified.
   - Take from `latest.md` anything newer.
   - **Only this session's work goes in the summary.** Each `other:` or `unattributed:` line becomes one line under Drift (`Other session <id8>: <path>`), never items. If nothing is `own:`, treat it as step 2 (no checkpoint).
   - If this conversation already holds the compact summary (it begins "This session is being continued…"), skip reading `latest.md`; it is the same text.
   - Add any work in this conversation that happened after the newest timestamp.
   - If `$d/DECISIONS.md` exists, take its active decisions: `bash ~/.claude/hooks/harnessoperator/decision-log.sh list`.
   - If `$d/PLAN.run/` exists, a plan is being run: take `bash ~/.claude/hooks/harnessoperator/plan-run.sh status "$d/PLAN.md"` (every step, its state, and the summary line with the next action).
   - **Re-check live state** in every repo the checkpoint names:
     `git status -sb; git branch -vv; git log --oneline -10 --all --decorate; git log --branches --not --remotes --oneline`
     Also run health or URL checks where the checkpoint claims a deploy.
   - Any Done or In-progress item, or any branch or deploy state, that differs from the checkpoint is **drift**. If there is drift, say so in one line and offer `/checkpoint`. Do not rewrite the file yourself.

4. **Present** in chat, not as a file, with this layout:

```
## Summary — <project> — checkpoint <YYYY-MM-DD HH:MM> (<source file path(s)>)

### Goal
One or two lines.

### ✅ Done
- <what> — <where: file/branch/SHA/PR/version> — <how verified>

### 🔄 In progress
- <what> — stopped at <exact point> — next: <exact command/edit> — blocker: <if any>

### ⏳ Not started
1. <priority order>

### ⚠️ Drift since checkpoint
- <what the checkpoint says vs what is true now> (or "None")

### Decisions & gotchas to remember
- short bullets; active decisions by their D-number from DECISIONS.md

### ▶ Resume here
1. 2. 3.

### ❓ Open questions
```

Rules: exact paths, SHAs, URLs and versions. Write UNVERIFIED next to anything not re-checked. Never print secret values. Leave out empty sections, except Drift. End with the path(s) of the checkpoint file(s) used.
