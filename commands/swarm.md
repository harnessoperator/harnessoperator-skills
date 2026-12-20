---
description: Split a task across N subagents with a fixed model mix — Sonnet for lighter work, Opus for heavier work, Fable to review everyone's output; given an approved /plan, runs it with any N, each step on the model the plan chose
argument-hint: "<N> [task], e.g. '10' or '6 audit the billing module'"
---

Run this as a swarm: $ARGUMENTS

The first word is **N**, the total number of subagents. The rest is the task. If there is no task text, use the current task in this conversation. No N → ask once. N ≤ 0 or not a number → say so and stop.

## 0. An approved plan changes the rules

Check first: `d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)`; does `$d/PLAN.md` exist with `status: approved`? If it does and the task text is empty or says "the plan", **swarm the plan** (below) instead of steps 1 to 3. Otherwise carry on with step 1 as written. A plan that is still `draft`: say so and stop. If `$d/PREPARE.md` exists and its status is not `ready`, say what is still missing and ask whether to go on anyway.

### Swarm the plan

N is how many agents may run **at the same time**. The plan, not a fixed mix, decides each agent's model: every step carries its own (`Sonnet 5.5`, `Opus 5.5` or `Fable 5.2`), chosen as the cheapest that can pass its Check. The same plan runs with N = 1 (one step at a time, in order) or N = 20 (everything that is ready at once); the dispatcher never starts a step before its dependencies are finished, and never runs two steps together that write the same file.

Set `PLAN="$d/PLAN.md"` and `RUN=~/.claude/hooks/harnessoperator/plan-run.sh`. State the shape in one line before launching, from `bash $RUN waves "$PLAN"`: the number of steps, waves, the widest wave and the model mix, e.g. `plan swarm 8: 14 steps · 5 waves · widest 4 · 9 sonnet · 4 opus · 1 fable`. If N is larger than the widest wave, say the extra agents will idle and use fewer.

Loop until the dispatcher says `ALL DONE`:
1. `bash $RUN ready "$PLAN"` lists the steps that can start now (id, model, size, title), biggest first.
2. For each, while fewer than N agents are running: `bash $RUN claim "$PLAN" <id> <agent-name>` (it refuses a step already taken), then launch one Agent with `model` set to the step's model (`sonnet`, `opus` or `fable`; never `subagent_type: "fork"`, which ignores `model`). Launch all of them in one message. The brief is exactly `bash $RUN order "$PLAN" <id>` (the Goal, Current state, Baseline and that one step), plus: do only this step; touch only the files its Touches lists as written; run its Check and report the output; when it passes, commit only your own paths (`git commit -m "step <id>" -- <paths>`; retry once if the index is locked); stop after two identical failures and report; report what you changed (paths), what you verified, what you did not.
3. When an agent reports, run the step's Check yourself before believing it. Pass: `bash $RUN done "$PLAN" <id> "<the evidence>"`. Fail: `bash $RUN fail "$PLAN" <id> "<why>"`, then decide with the user whether to retry (`release`) or stop. Then go back to 1.
4. `bash $RUN status "$PLAN"` shows every step; a claim with no report long after its Size suggests a lost agent: `release` it and relaunch.

When it says `ALL DONE`: launch a Fable reviewer (as in step 4 below) over every step's report and the changed paths, then run `/is-done`. Never call the plan finished from the agents' reports alone.

Sessions you did not launch from here (other windows, `/adventure` workers) can join the same plan on their own: each loops `bash $RUN next "$PLAN" <name> <models>` (models, e.g. `sonnet,opus`, limits what it will take), does the step it prints, and calls `done`; `WAIT` means nothing is ready yet, `ALL DONE` means stop.

## 1. Compute the mix

```
reviewers = 0 if N < 7 else ceil(N / 10)   # model: "fable"
workers   = N - reviewers
sonnet    = round(workers * 2 / 3)          # model: "sonnet"
opus      = workers - sonnet                # model: "opus"
```

Use this table, don't recompute:

| N | Sonnet | Opus | Fable |
|---|---|---|---|
| 1 | 1 | 0 | 0 |
| 2 | 1 | 1 | 0 |
| 3 | 2 | 1 | 0 |
| 4 | 3 | 1 | 0 |
| 5 | 3 | 2 | 0 |
| 6 | 4 | 2 | 0 |
| 7 | 4 | 2 | 1 |
| 8 | 5 | 2 | 1 |
| 9 | 5 | 3 | 1 |
| 10 | 6 | 3 | 1 |
| 11 | 6 | 3 | 2 |
| 12 | 7 | 3 | 2 |
| 15 | 9 | 4 | 2 |
| 20 | 12 | 6 | 2 |

Before launching, state the mix in one line, e.g. `swarm 10: 6 sonnet · 3 opus · 1 fable`.

## 2. Split the work

- Break the task into exactly `sonnet + opus` independent pieces. Pieces that would edit the same files must not run in parallel. Merge them into one piece, or give each agent `isolation: "worktree"`.
- **Opus** gets the heavier pieces: design decisions, tricky logic, security, money, cross-file refactors, root-cause debugging.
- **Sonnet** gets the lighter ones: reads and sweeps, mechanical edits, tests, docs, fixtures, checks.
- If the task has fewer real pieces than workers, don't invent busywork. Say how many you actually use, and why.

## 3. Launch

- Launch all workers in **one message** (parallel Agent calls), each with `model` set explicitly. Never use `subagent_type: "fork"`: forks ignore `model`.
- Make each brief self-contained: the goal, the exact files or area, what's already ruled out, what "done" looks like, and "report: what you changed (paths), what you verified, what you did not".
- Wait for the completion notifications. Never predict results.

## 4. Review (only when Fable count > 0)

Launch the Fable reviewer(s) (`model: "fable"`) only after **all** workers report. With 2+ reviewers, split the workers' output between them. Give each reviewer the workers' reports and the changed paths, not your own conclusions. Ask it to check correctness, missed callers and tests, conflicts between agents' changes, and claims not backed by evidence, and to return findings with file:line.

## 5. Finish

Fix confirmed review findings, or delegate the fixes. Then report concisely: what each agent did, what the reviewers found, and what's still unverified.
