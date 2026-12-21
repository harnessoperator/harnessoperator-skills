---
description: Gather everything an approved plan needs before any building - collects the needs of every step into one checked list, waits for your changes, and on "go" or "start" prepares what is the agent's and runs the plan step by step through the dispatcher, each step on its own model
argument-hint: "[empty | go | start | prepare only | changes to the list]"
---

Get everything in place that the plan's steps need, so nothing stops the work halfway. Arguments: $ARGUMENTS

`/prepare` reads `PLAN.md` (from `/plan`). It does not plan and does not build until told. It writes `PREPARE.md` beside the plan.

Run every command from the session's working directory (umbrella rule as in `/checkpoint`).

## 1. Find the plan

`d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)`; read `$d/PLAN.md`, `$d/BRIEF.md` and the definition named on the plan's `- definition:` header line (not `done-contract.sh path`, which names this session's file, and this may be a different session from the one that planned). Set `PLAN="$d/PLAN.md"` and `RUN=~/.claude/hooks/harnessoperator/plan-run.sh`.

- **No `PLAN.md`:** say so and offer `/plan`. Stop.
- **Plan `status: draft`:** say "The plan is not approved yet", show nothing else, and stop. Preparing for a plan that may change wastes work.
- **An earlier `PREPARE.md`:** this is a continuation. Re-check each item against the world now (step 3), keep the ids, and show only what changed.

## 2. Collect the needs

Start from the plan's own words: `bash ~/.claude/hooks/harnessoperator/plan-check.sh needs "$d/PLAN.md"` prints every declared need, merged, with the steps that use it. Then go through the steps and substeps yourself (their **Touches**, **For the AI** and **Check** lines) for what the plan forgot. Build one list:

- Merge duplicates: the same need for several steps is one item, listing every step that uses it.
- A need marked `produced by <id>` is a file an earlier step creates. It is not gathered; list it under "Already ready" as `made by step <id>`.
- Add what the plan forgot but the steps clearly require (a tool a command needs, a folder a path points at). Mark these `added by /prepare`; they are the user's to veto.
- Add the run's own needs, which no step declares:
  - `environment`: the project folder from the plan's `- folder:` line exists; in a git repo the tree is clean and a commit can be made (`git status --short` empty, `git config user.email` set), since every step ends with its own commit.
  - `tools`: each model the plan uses can be launched from this session (`bash $RUN cost "$PLAN"` names them), and every tool a step needs is reachable from a subagent, not only from this session (a browser pane, an MCP server, a signed-in CLI).
  - `approvals`: one item per one-way door, naming its step and approver (`bash $RUN waves` lists the steps; the plan's Door lines name the approvers). The approval itself is given at run time, with `plan-run.sh approve`; listing it now means nobody is surprised.
  - `environment`: the number of agents. `widest: N` from `bash $RUN waves "$PLAN"` is the most that can work at once; more is waste.
- Group by kind: `info`, `access`, `files`, `tools`, `environment`, `approvals`, `time`.
- Give each item an id `N1, N2 ...` and keep it forever.

Each item has:

- **Need:** its exact name.
- **Used by:** the step ids.
- **State:** `ready` (checked just now), `missing`, `unknown` (could not check), `waived` (the user said to skip).
- **Owner:** `agent` (I can get it), `user` (only the user can: sign in, decide, pay, provide a file), `external` (wait for a third party or a queue).
- **How:** the exact command, URL, path or question that gets it. Unavailable? Say what to do instead.
- **Ready when:** a binary check, in backticks where it is a command.

## 3. Check what is already there

Check each item now, don't answer from memory: does the file exist, does the command run (`command -v`, `--version`), is the MCP tool or skill loaded, is the host reachable, is the key set (check that the variable or file exists and is non-empty; never print the value). A check you could not run is `unknown`, never `ready`.

Also check that the environment can actually run each step's **Check**: the test, type-check, lint or script it names exists and runs on this machine. A step whose check cannot run is a missing need (`tools` or `environment`), found now rather than at the end.

Reading and checking only. Install nothing, download nothing, create nothing, spend nothing in this step.

## 4. Show the list and wait

Show:

```
## Prepare — <project> — <plan goal, short>   (<PLAN.md path>)
<n> needs · <n> ready · <n> missing · <n> unknown
<n> steps: <n> sonnet · <n> opus · <n> fable · <n> S · <n> M   (from plan-run.sh cost) · widest <n>

### Yours to provide
- N3 · info · <need> — used by 2.1, 4 — <the exact question or action>

### Mine to prepare
- N5 · tools · <need> — used by 1.2 — how: `<command>` — ready when: `<check>`

### Waiting on others
### Already ready
### Added by /prepare (veto any)
```

End with one line: "Change anything, or say `go` / `start`." `go` and `start` mean the same.

**Stop and wait.** Silence, a question back or "looks fine" is not a go. Changes (add, remove, waive, reword, move an owner): apply them, quote the user's words in History, show the changed items, wait again. A need the user waives is recorded as waived and the dependent step is flagged, not hidden.

Save the list as `$d/PREPARE.md` (archive an earlier one like `/brief` does: `mv` to `PREPARE-<date>.md`) with a short header (plan path, definition path, status `listed`), the items with every field above, and a History section. No secret values.

## 5. On "go" or "start"

1. Set the status to `preparing`.
2. Do every `agent` item, in order of the steps that need them first. After each, run its **Ready when** and write the evidence beside it (`<YYYY-MM-DD HH:MM> — <quoted result>`).
   - Stay inside the plan and the brief's scope and Don't touch.
   - **Ask first, even now:** downloading files from the internet (name, source, size), installing system-wide software, creating accounts, anything that spends money or is one-way. The user's "go" covers preparing what the list showed, not these.
   - A need that fails twice the same way: write `blocked: <what was tried, what it showed>`, go on to the next. No third way without the user.
   - Never do a `user` item. Never fabricate a value for one.
3. Re-check every item fresh. Then:
   - **All `ready` or `waived`:** status `ready`. Say "Prepared: <n> of <n>" and list nothing else.
   - **User items or blockers left:** status `waiting`. List each with its exact action and which steps it holds back. Steps whose needs are all ready may start anyway; name them.

## 6. Start the work

Unless the user said "prepare only": when the status is `ready` (or some steps are unblocked), run the plan through the dispatcher (`plan-run.sh next`), one step at a time, which is `/swarm 1` on this plan. Never follow the plan by hand in this session: that drops each step's model and leaves no record a later session or `/swarm` can resume from.

Loop:
1. `bash $RUN next "$PLAN" prepare` prints the next step's id (it also claims it), or:
   - `GATE <id> <approver>`: a one-way door. Show the step's What and ask its approver. On a clear yes, `bash $RUN approve "$PLAN" <id> "<their words, quoted>"` and loop; otherwise stop.
   - `WAIT`: should not happen with one agent; run `bash $RUN status "$PLAN"` and say what is in flight.
   - `BLOCKED ...`: a step failed or a spike was refuted. Show `status` and stop; the user decides between a retry (`release`) and `/plan <change>`.
   - `ALL DONE`: go to the last paragraph.
2. Launch one Agent with `model` set to the step's model (the `model:` line of its order: `sonnet`, `opus` or `fable`; never `subagent_type: "fork"`, which ignores `model`). Its brief is exactly `bash $RUN order "$PLAN" <id>`.
3. When it reports, run the step's Check yourself before believing it. Pass: `bash $RUN done "$PLAN" <id> "<the evidence>"`. A spike that answered no-go: `bash $RUN refuted "$PLAN" <id> "<the evidence>"`. Fail: run the step's own undo, then `bash $RUN fail "$PLAN" <id> "<why>"`, and ask whether to retry.
4. Back to 1. A need that was waived holds back the steps that use it: say so when one comes up.

On `ALL DONE`, do what `/swarm` does at the end: a Fable review of the changes, then `/is-done`. For more than one agent at a time, the user runs `/swarm <N>` instead; it uses the same dispatcher and ledger, so either can pick up where the other stopped.

With `prepare only`, stop after step 5 and say "Ready. Say `start` to run the plan, or `/swarm <N>` to run it with N agents."

Rules:
- The plan's Needs are the source; this command collects and verifies, it does not redesign the plan. A needed change to a step goes back through `/plan`.
- Exact paths, commands and URLs. Never print secret values; refer to credentials by name.
- Never merge, deploy, publish, send or spend as part of preparing.
- If the `harness-operator` MCP tools are available, send `report_status` with the one-line state at the start and end.
