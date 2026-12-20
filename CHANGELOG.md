# Changelog

## Unreleased

- **`/plan` and `/prepare`: a detailed plan, then everything it needs, before any build.** `/plan` reads the brief and the definition of done, attacks the premise, and writes `PLAN.md`: each step and substep has a title, what, instructions for the AI, why, needs, a binary check, one-way or two-way door, and the criteria it covers, with a criterion-to-step coverage table. It stops for approval. `/prepare` refuses an unapproved plan, merges all needs into one checked list (yours, mine, waiting on others), waits for changes, and on `go` or `start` prepares the agent's part and begins step 1 (`prepare only` stops before it). It asks first before downloads, system-wide installs and spending. Nineteen commands. 4 new tests (348 in all).
- **New hook `checkpoint-guard.sh` (PreToolUse) enforces two checkpoint rules in code.** An edit, write or shell command that adds a numbered `## D<n>` heading to a `DECISIONS.md` by hand is refused with the `decision-log.sh add` command to use; superseding an entry still works. A `CHECKPOINT.md` written without `session: <this session>` is refused. `HO_CHECKPOINT_GUARD=off` disables it; `/doctor` checks it.
- **New `scripts/checkpoint-own.sh`:** sorts a checkpoint folder's files by their `session:` line and prints only this session's. `/checkpoint` and `/summary` take their sources from it, so another session's work is named, never merged in.

- **Fix: sessions opened in the same non-repo folder shared one checkpoint folder.** Nine unrelated sessions started in one website folder all wrote there: `/summary` showed one session another's in-progress work, `/checkpoint` carried those sections forward, and two sessions both logged a D20. Outside a git repo, each session now gets its own folder (`<folder-slug>--session-<id8>`) unless it works in a project below it; repos still share one folder per project. New `scripts/checkpoint-dir.sh` is the one place the commands ask for the folder.
- **`/checkpoint` and `/summary` keep to this session's work.** `CHECKPOINT.md` records its `session:`; another session's file is named in one line, never merged in.
- **`decision-log.sh add` numbers decisions under a lock**, so sessions logging at once never get the same ID; `check` (and a warning in `list` and at session start) names IDs used twice.

## 0.5.0 — 2026-12-16

**Start from an idea, explore in parallel.** New since 0.4.0: `/idea` takes an idea in your own words to a researched plan and a definition of done you approve before anything is built, and `/adventure` sends a swarm of `/try` agents into different unexplored territories at once. Seventeen commands and three hooks in all, still only bash and jq. 280 tests, run on macOS for this release.

- **`/idea <idea>`: start new work from a sentence.** Researches the idea (code, decision log, primary sources, prior art, each finding sourced and marked checked or inferred), writes a plan and proposes done criteria in `/define-done`'s format, then stops for approval. On approval it writes `BRIEF.md` in `/brief`'s shape (plus Plan and Research sections) and the definition of done through `done-contract.sh save`, so `/is-done`, `/done`, `/checkpoint` and the hooks pick them up unchanged. Seventeen commands.
- **`/adventure N [what to push]`: a swarm of tries.** The `/swarm` model mix, with every worker running the try section of `/try` in its own territory and worktree, at the highest effort. The session first writes the boring answer and the ten obvious improvements as a forbidden list; Fable reviewers open every result, strike safe ideas and rank the rest by daring × realness. Nothing is merged. Sixteen commands.
- **Guide: fourteen use cases.** `docs/GUIDE.md` covers `/adventure` in depth and adds the Explore and Keep stages.

## 0.4.0 — 2026-12-13

**Two new ways to use finished work.** New since 0.3.0: `/distill` turns a run that worked into a skill that repeats it from a different starting point, and `/try` launches the bold version of an idea in a subagent on the strongest model, in its own worktree, never merged. Fifteen commands and three hooks in all, still only bash and jq. 274 tests, CI on Ubuntu and macOS.

- **`/try <idea>`: the big swing.** Names the sensible answer and refuses it, goes to the bottom of the subject, generates at least seven directions, picks the boldest one it can make real and builds it, moment first. The session only launches it: the try always runs in a subagent on the strongest model at the highest effort, in its own git worktree, and is never merged. Smallest-diff, house-pattern and literal-scope rules are suspended; data, secrets and everything that publishes, deploys, merges, spends or deletes are not. The report says what is real, what is stubbed, which rules were broken on purpose and how to remove the result. Fifteen commands. 3 new tests (274 in all).
- **`/distill`: finished work becomes a skill.** `/distill <folders, keywords or session ids> [as <name>]` rebuilds the path that worked from the saved sessions and writes a skill that repeats it from a different starting point. `scripts/distill-gather.sh` finds every session that worked in a folder (by working directory, so sessions started in a parent folder count), with checkpoints, decision logs and memory notes, and writes an evidence pack to `~/.claude/distill/<name>/evidence/`: typed messages, commands with run counts, files with rewrite counts, tools, and failed calls, with secret-shaped values blanked. The command sorts every value into constant, input, choice or accident, agrees it with the user, and writes `~/.claude/skills/<name>/` (SKILL.md, intake form, stage references, gotchas, generalized scripts, PROVENANCE.md). `scripts/distill-check.sh` fails a package that names a missing file, holds a secret, or still carries the source run's values; a cold read by a fresh subagent finds the rest. `/distill update <name>` folds a later run back in. Fourteen commands. 16 new tests (271 in all).

## 0.3.0 — 2026-12-10

**One definition of done per session.** New since 0.2.0: `/define-done`, `/is-done` and `/done` write down what done means as checks with owners, measure it, and close it only when every check passes; the evidence gate holds "done" to those checks and, for one week, records the replies that would have been refused. Thirteen commands and three hooks in all, still only bash and jq. 255 tests, CI on Ubuntu and macOS (now on the `macos-15-intel` runner, since GitHub stopped giving `macos-latest` jobs a runner on 2026-12-08).

- **Done gate v3, records-only week.** The evidence gate notes every reply that calls the work done while this session's open definition still has unticked criteria, in `done/gate.jsonl` beside the definition (claim, open criteria, whether code was edited). Nothing is blocked; the week's lines show how often "done" or "OK" would have been refused before blocking ships as a per-session opt-in. 4 new tests (255 in all).
- **`/define-done`, `/is-done`, `/done`: one definition of done per session, measured and closed.** `/define-done <goal>` turns a sentence into checkable criteria, each with an owner (`agent`, `user`, `external`), a check and a step on the ladder `agreed → built → checked → integrated → live → proven → closed`; it asks at most three questions, each with a default. `/is-done` runs every check now, writes the evidence into the definition and stops with the agent's next steps and the user's moves. `/done` does the agent's part, proves every criterion again and closes the records; it never says "done" with a gap, and `force:`, `waive C<n>:` and `drop:` close with the user's reason on record. The definition lives at `~/.claude/checkpoints/<project>/done/<session-id>.md`, written through `scripts/done-contract.sh`.
  - The evidence gate holds "done" to the commands of this session's open criteria (waived ones are skipped), as it already does for the brief.
  - After a compaction, the session is pointed back at its definition with its open count and the open criteria word for word (first 10, then "+N more"). A new session is told when an earlier one left a definition open in the same project, and picks it up only on the user's yes.
  - 32 new tests (251 in all).
  - The commands write the definition only through `done-contract.sh save` (whole file on stdin, refused unless it looks like a contract, replaced by rename) and `archive done|dropped`: the first real run showed Claude Code refusing its Write tool under `~/.claude` in a headless session. `others` skips a definition this session picked up (same `id`).

## 0.2.0 — 2026-11-25

**Three groups of skills now:** Remember (work survives compaction and new sessions), Prove (agree the task, check every claim) and Run (swarms, context audit, health checks). New since 0.1.0: `/swarm`, `/context-audit`, `/compact-check`, `/lesson` (with `/lesson mine`), `/decision`, `/brief` with its guard, the evidence gate, project picking, `/doctor` and `/cure`. Ten commands and three hooks in all, still only bash and jq. 219 tests, CI on Ubuntu and macOS.

- **`/doctor` and `/cure`**: find what is broken in the setup, then fix it. Hooks fail silently by design, so a broken install looks like a working one.
  - `scripts/doctor.sh` is read-only. It checks:
    - jq is present and `settings.json` is valid JSON;
    - each hook is present, executable, the same as the checkout and wired exactly once with the right matcher;
    - a smoke test of each hook, the commands and the compact instructions;
    - a gate switched off in settings, and hooks that point at a missing script;
    - this project's last checkpoint (INCOMPLETE?) and brief (weeks old?).
  - Each finding carries its fix, labelled safe, ask or manual.
  - `scripts/cure.sh` holds the fixes: reinstall, chmod, unset-env, remove-hook, restore-settings and archive-brief. Each one is narrow and backs up what it changes, and it writes `settings.json` only if the result is valid JSON.
  - `/cure` runs the doctor fresh. It applies the safe fixes, asks once for the ask ones (`/cure all` skips the question) and spells out the manual ones. Then it runs the doctor again and reports before → after.
  - `install.sh` now records its checkout in `~/.claude/hooks/harnessoperator/source`, so the doctor can compare against it and the cure can reinstall from it.

- **The brief is enforced, not just written.** A new `PreToolUse` hook, `hooks/brief-guard.sh`, refuses Edit, Write, MultiEdit, NotebookEdit and lean-ctx patches to any path or glob written in backticks under the brief's "Don't touch", and tells the model to ask before changing the brief. When a turn that changed code calls the task done, the evidence gate now checks that every command in backticks under "Done means" ran after the last edit, and names the items that didn't. Both bind only a session whose transcript names the brief, so a brief left from an old task never blocks unrelated work. Prose items stay advisory, and shell writes are not checked. `HO_BRIEF_GUARD=off` disables the guard.

- **`/lesson mine`**: a correction copied into forked or resumed sessions is listed once, not once per copy. The copies keep their timestamp and session id, which is what the dedupe matches on. On the first real run, one message showed up 17 times; across 615 transcripts the hits went from 113 to 71.

- **`/lesson mine [days] [all]`**: finds the corrections nobody filed. `scripts/lesson-mine.sh` reads this project's session transcripts (or every project's with `all`, last 30 days by default) and lists the typed messages that read like corrections, newest first, each with the end of the reply it answered. Hook notes, tool output, agent and scheduled-task messages, sidechains, forwarded tasks, pasted text, bare "stop" and a "no" answering a question are left out. These filters were tuned on real transcripts. The model groups repeats, drops what an existing rule covers, and files only the lessons the user picks.

- **Evidence gate**: "fixed" before a noun ("a fixed version", "fixed width", "a fixed mix") means pinned or constant, not repaired, and is no longer read as a claim that a fix works. "The bug is fixed" still needs a check. This was the gate's third false alarm in live use, and it is now a regression test.

- **Project picking at session start**: a new session in a non-repo folder that holds two or more git repos is told it is in a workspace, not a project. Before the first edit or command, it settles which project the task is in: from the user's message, or by asking in one line with the five most recently active repos offered. It then works from inside that project, so the project's `CLAUDE.md` applies and its checkpoints are filed there. A plain non-repo project, with fewer than two repos below it, is not affected.

- **Evidence gate**: edits to temp files (the session scratchpad, `/tmp`, `/var/folders`) no longer make an earlier check stale. They sit outside the project, so they can't change what the check proved. Found when a helper script written after the test run triggered a false alarm. Covered by a regression test.

- **`/brief [task and/or focus]`**: before work starts, writes the task back as a brief the user confirms: the task and focus in their words, the goal, checkable "Done means", in and out of scope, what not to touch, assumptions and blocking questions. A focus such as `/brief UI is the most important part` changes priority, not scope. It is saved as `BRIEF.md` beside the checkpoints, with earlier briefs archived. A compacted session is pointed back at it, and `/checkpoint` takes its Goal from it.

- **Fix: after a compact, a session could be pointed at another session's checkpoint.** Claude Code can fire SessionStart before PostCompact has written the summary. In an umbrella folder the hook then fell back to the umbrella's `latest.md`, which belonged to whichever session compacted last. It now finds the session's folder from the transcript PreCompact saved, claims `latest.md` only when its `session:` line matches, and says where the summary will land. Found live; now a regression test.

- **`/decision`**: a per-project, append-only `DECISIONS.md` beside the checkpoints. Each entry records what was decided, by whom, why, what was rejected, its scope and its status; a later entry supersedes an earlier one without rewriting it. `scripts/decision-log.sh` handles the path, the next ID and the active list. `/checkpoint` adds its "Decisions made" items, `/summary` lists the active ones, and every new or freshly compacted session is told how many decisions are in force and where.

- **Evidence gate**: "live" for a local tool means installed. When the reply talks about installing, an install script or a `cmp`/`diff` against the installed copy now counts as evidence. A claim that a URL is live still needs a request. A turn that answers the gate's own feedback is never nudged again. Both came from the gate's first live false alarm, and both are regression tests.

- **`/lesson`**: turns a correction into one rule with its why and how to apply it, in the user's own words and never strengthened, filed once in global `CLAUDE.md`, project `CLAUDE.md` or memory. `scripts/lesson-search.sh` lists the possible homes and every existing line on the topic (the global file and its `@imports`, `CLAUDE.md` files up the tree, rules folders, and the memory index, descriptions and feedback notes), so a duplicate is strengthened instead of added and a conflict goes to the user.

- **Evidence gate** (`hooks/evidence-gate.sh`, a `Stop` hook): when the final reply claims tests pass, something is deployed or live, merged or pushed, fixed, or builds, it checks that the turn ran something that shows it, after the last code edit. If not, it sends the model back once to prove the claim or mark it UNVERIFIED. It ignores code, quoted words, negated or hedged sentences, and turns that relayed subagents' work. Replayed over 406 real turns, it blocked 3, all of them claims made from memory. `HO_EVIDENCE_GATE=off` disables it.

- **`/context-audit` inventory**: a memory note that is not in the index but is linked from a topic file the index links now counts as reachable and isn't flagged. Only notes that are neither get reported as unreachable. This lets a large memory keep its always-loaded index small.
- **`/compact-check`**: answers "should I compact, and is it safe right now?" in three lines. `scripts/compact-check.sh` measures the context from the last model turn's token usage in the session transcript, against a window that is detected (`HO_CONTEXT_WINDOW`, a `[1m]` model id, or a context already past 200k) or stated as assumed. It also lists repos touched with uncommitted and unpushed work, and checkpoint age. The model adds work in flight. Read-only.
- **`/context-audit`**: audits everything loaded before the first message. `scripts/context-inventory.sh` measures it from the session transcript: sizes, files cut off on load, memory index faults, dead paths, stray HTML and stale dated claims. The model then judges contradictions, duplicates, misplaced and vague rules. Reports go to `~/.claude/context-audits/<project>/`, and fixes are applied only on approval.
- **Umbrella folders**: a session started outside any repo, in a folder holding several projects, no longer shares one checkpoint folder with every other such session. The compact hook files it under the sub-project its transcript touched most. `/checkpoint` and `/summary` use the same rule, and a new session there lists the newest project checkpoints. Non-repo folders are now keyed by their symlink-free path. Hidden folders are skipped as projects (`.claude` is config), but a repo one level inside one (a `.wt/<branch>` worktree container) still counts.
- **`/checkpoint`** no longer overwrites history: the previous `CHECKPOINT.md` is moved to `CHECKPOINT-<YYYY-MM-DD_HHMMSS>.md` (its write time) before the new one is written.
- **`/swarm N [task]`**: splits a task across N subagents. The mix is ⅔ Sonnet and ⅓ Opus, plus from N = 7 one Fable reviewer per 10 agents, which checks the workers' output after all of them report. A test keeps its mix table in step with the formula.

## 0.1.0 — 2026-11-17

First public release.

- **compact**
  - Every compaction saves a resumable checkpoint to `~/.claude/checkpoints/<project>/`: a dated summary plus `latest.md`, and the raw transcript as a hardlink.
  - Compact instructions in `CLAUDE.md` require the In progress, Not started, State of the world and Resume here sections. Summaries that miss one are flagged `INCOMPLETE`, with a warning.
  - After a compact, the session is pointed at its own checkpoint and transcript.
  - A new session gets a one-line pointer to the project's last checkpoint.
  - Retention: 10 dated summaries per project and 60 days of transcripts. Both can be changed.
- **`/checkpoint`**: a verified, structured `CHECKPOINT.md` that carries items forward and keeps a history.
- **`/summary`**: done, in progress and not started, checked against live git state, with drift detection. `/summary all` gives a table across every project.
- Idempotent `install.sh` and `uninstall.sh`, with backups.
- 78 black-box tests; CI on Ubuntu and macOS.
