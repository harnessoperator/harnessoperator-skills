---
description: A swarm of /try agents - N subagents in the swarm model mix, each sent into a different unexplored territory to push the project somewhere nobody's first, second or tenth thought would go, each in its own worktree, Fable judging which swings are real
argument-hint: "<N> [what to push], e.g. '10' or '6 the onboarding flow'"
---

Run this as an adventure: $ARGUMENTS

The first word is **N**, the total number of subagents. The rest is what to push. If there is no text after N, use the current project or task in this conversation. No N → ask once. N ≤ 0 or not a number → say so and stop.

An adventure is `/swarm` with `/try` inside every worker: the same model mix, but nobody gets a sensible piece of work. Each worker gets its own territory and takes the big swing there. The point is breadth of daring: N different far-out directions, not N copies of the same good idea.

**An approved plan is not an adventure.** If the user asks to run `PLAN.md` (`status: approved` in `$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)`), this is `/swarm N` on the plan, not territories: every worker loops `bash ~/.claude/hooks/harnessoperator/plan-run.sh next "$PLAN" <name> [models]`, runs the step it is given from `plan-run.sh order`, and records `done`, `fail` or `refuted`; `WAIT` means try again shortly, `GATE` and `BLOCKED` mean stop and tell the user, `ALL DONE` means stop. Follow `/swarm`'s "Swarm the plan" section for the rest.

## 1. Compute the mix

Same mix as `/swarm`, don't recompute:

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

Other N: `reviewers = 0 if N < 7 else ceil(N/10)`, `workers = N - reviewers`, `sonnet = round(workers*2/3)`, `opus = workers - sonnet`.

State it in one line before launching, e.g. `adventure 10: 6 sonnet · 3 opus · 1 fable`.

## 2. Burn the obvious ideas first

Before assigning anything, learn the project enough to know what it is (read its CLAUDE.md, README, the core files). Then write down, quickly and honestly:

- **The boring answer:** what a competent agent would deliver for this, in one line.
- **The first ten thoughts:** the ten improvements anyone would list for this project. These are the **forbidden list.** No worker may deliver any of them, or a polished version of one.

Writing them down is what pushes everyone past them. This is the floor, not the target.

## 3. Hand out territories

Give each worker a different **territory**: a direction far enough from the forbidden list that it could not be anyone's first idea. Make them as different from each other as possible, so the swarm covers ground instead of piling up in one spot. Draw on lenses like:

- ten times more (bigger, faster, richer, cheaper, and "a bit better" is not allowed)
- the assumption nobody checks here, removed
- upside down: the opposite of the normal approach, in the case where it wins
- stolen from an unrelated field (games, biology, logistics, music, finance, cartography, film…)
- alive: it responds, learns, moves or shows its own working
- all of it: the whole thing where everyone else does a slice
- a different user entirely, a different medium, a different scale, a different century
- the version the project's builder would make if nobody reviewed it

A territory is a direction, not a spec: one line saying where to go, so the worker still finds its own swing there.

- **Opus** gets the territories with the deepest unknowns: novel architecture, hard algorithms, the ideas most likely to hit a wall.
- **Sonnet** gets territories that are wild in concept but buildable in scope.
- Fewer real territories than workers? Don't invent filler. Say how many you use and why.

## 4. Launch

- All workers in **one message** (parallel Agent calls). Each one: `model` set explicitly (`"sonnet"` / `"opus"`), `effort: "max"`, `isolation: "worktree"`. Never `subagent_type: "fork"`: forks ignore `model`.
- **Each brief is self-contained** and contains, in this order:
  1. Everything from `# The try` to the end of `~/.claude/commands/try.md`, **read fresh and pasted word for word** (so a change to /try reaches every adventure).
  2. The user's words, the project folder, the files that matter, and anything from this conversation the work depends on. The subagent starts cold.
  3. **Your territory:** the one line from step 3. Go there and nowhere else.
  4. **The forbidden list** from step 2, and: "Other agents are exploring other territories at the same time. A result that lands near the forbidden list or drifts into a generic improvement is a failed adventure, however good it is."
  5. The user's standing rules that are never suspended (data, secrets, nothing published, sent, deployed, merged, spent or deleted).
- **Not a git repository?** Worktrees can't be made. Tell each worker to build in its own new folder beside the project, `adventure-<slug>/<n>-<territory-slug>`, and change nothing outside it. Branch names in a repo: `adventure/<slug>/<n>-<territory-slug>`.
- Wait for every completion notification. Never predict results.

## 5. Judge (only when Fable count > 0)

Launch the Fable reviewer(s) (`model: "fable"`, `effort: "max"`) only after **all** workers report. With 2+ reviewers, split the workers between them. Give each the workers' reports, territories, worktree paths and the forbidden list, never your own opinions. Ask it to:

- open or run each worker's **moment** itself and say what it actually saw;
- strike any result that is really on the forbidden list, or a safe idea in costume;
- check every "real or not" claim against the code; flag stubs passed off as working;
- rank the survivors by **daring × realness**, and name the one or two worth pushing further and what that would take.

## 6. Finish

Report concisely, best first:

- **Ranking:** each surviving adventure, one line: territory, the moment, real or not, worktree path + branch.
- **Struck:** which ones fell back to safe ground, in a line each.
- **What you checked yourself** vs only relayed.
- **The boring answer and forbidden list,** so the user can still ask for them.
- **Cleanup:** the one command that removes all the adventure worktrees and branches.

Nothing is merged, deployed, published or sent. Which adventure goes anywhere is the user's call.
