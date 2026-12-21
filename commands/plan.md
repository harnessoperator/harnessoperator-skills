---
description: Turn an agreed idea and definition of done into a plan any agent can carry out cold - grounded in the real code and a measured baseline, riskiest unknowns first, every step with exact files, needs, a check that can fail, edge cases and a way back - then machine-checked, cold-read and attacked by reviewers before you see it
argument-hint: "[empty | quick | changes to an existing plan, e.g. 'split step 3 finer']"
---

Turn what is agreed (the idea and what done means) into a plan that a fresh agent, with no memory of this conversation, could carry out step by step without asking a question, and that lets `/prepare` gather everything before the first step. Nothing is built here. $ARGUMENTS

`/plan` does not invent its own inputs. It reads what `/idea`, `/brief` and `/define-done` write and adds one file, `PLAN.md`, beside `BRIEF.md`. `/prepare` and `/swarm` run it through `plan-run.sh`, which keeps the run's state in `PLAN.run/`; `/is-done`, `/checkpoint`, `/summary` and `/adventure` read that state. `quick` skips the two reviewer passes (steps 8 and 9) and says so in the plan's History; use it for small, reversible work only.

Run every command from the session's working directory. In an umbrella folder (not a git repo, holding several projects), settle which project first and run them inside it, the same rule `/checkpoint` uses.

A plan fails in three ways: it was written about a project that does not exist (nobody looked), it hides its riskiest unknown in the last third (nobody put it first), or its checks cannot fail (nothing proves a step). Every rule below closes one of these.

## 1. Find the inputs

- The folder: `d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)`. Read `$d/BRIEF.md`: Goal, Plan, Research, scope, Don't touch, Assumptions, and the terms it mapped.
- The definition: `bash ~/.claude/hooks/harnessoperator/done-contract.sh path`, then read it. Its criteria (C1, C2 ...) are what the plan must reach.
- **Neither exists:** say so in one line, offer `/idea <the idea>`, stop. A plan without an agreed "done" has nothing to be checked against.
- **An earlier `$d/PLAN.md` and arguments that read as changes:** update that plan, keep every id (never renumber), run steps 6 to 10 again on what changed, stop for approval again. If a run has started (`$d/PLAN.run/` exists), the dispatcher refuses the changed plan until `bash ~/.claude/hooks/harnessoperator/plan-run.sh rebase "$d/PLAN.md"`, which re-opens only the steps whose text changed; finished, unchanged steps stay done. Re-plan this way when a spike is refuted, a step fails twice, an agent writes outside its Touches, or the baseline moves.
- A brief with a rough `## Plan` is the seed, not the answer: refine it, don't copy it.

Read the project's `CLAUDE.md` and its decision log (`bash ~/.claude/hooks/harnessoperator/decision-log.sh list`) so the plan contradicts no settled choice.

## 2. Ground it in what exists

Read before you plan. Plan against the project as it is, not as the idea imagines it.

- **Current state.** Open every file, config, endpoint and command the work touches; find how the project already does the same kind of thing and plan to match it. Where the area is large, send read-only subagents (Explore) down independent strands in parallel; each returns findings with sources, not file dumps. Each finding: what is true, its source (`path:line` or URL), and `checked` or `inferred`. Anything external that changes (an API, a price, a limit, a library version) comes from the primary source, with its date.
- **Baseline.** Run the project's own test, type-check, lint and build commands now, before any change, and record each command with its result and exit code. This is the line every later check is measured from: a failure that exists today is not the plan's to fix, and a step cannot claim it broke nothing without it. Nothing runnable: write "no checks exist" and plan their creation as the first step. Never fix a baseline failure here; list it.
- **Reach.** For each check the plan will rely on, confirm the tool that runs it can actually get to the thing under test: a browser pane may refuse a local `file://` page but open `http://localhost`; a page behind a sign-in, a service on another network or a device that is not connected may be out of reach. Where it cannot, plan the way in (serve it, a test account, a stub) as a Need, not a hope.
- **Scope.** Compare what you intend to create or change with the brief's In scope and Don't touch. Anything outside them (a new file, a new dependency, another folder) is an Assumption that asks the user at approval, never a silent extension.
- Mark anything you could not check `UNVERIFIED`. It is never written as fact.

## 3. Attack the premise, then list what the plan bets on

- **Premise check,** at most five lines: the premise you found, the strongest counterexample or cheaper way to the same outcome, and a verdict (holds, or what to change). If it fails, say so and propose the corrected plan; the user decides. Restate the goal in your own words so a misreading shows now.
- **Assumptions.** Everything the plan rests on that you did not check, one row each: `| A1 | the assumption | verify by: <command or question> | cost: S/M/L | open |`. The status is `open`, `verified` or `refuted`.
- **Riskiest first.** An assumption that would sink the plan if false gets a **spike** as its earliest step: Size S, a Check whose result is a go/no-go, and a line in "If it fails" saying which steps change. Never bury the unknown that decides everything in the last third. A spike ends in one of two records: `done` (go) or `refuted` (no-go, `plan-run.sh refuted <id> "<evidence>"`), which keeps every step that depends on it blocked until the plan is revised. The steps that need the spike's answer must list it in **Depends on**; a sentence such as "do not start if step 1 refuted A1" is not enforced by anything.

## 4. Design the steps

Phases are optional. Steps are numbered `1, 2, 3`; substeps `1.1, 1.2`. Split until a leaf is one thing an agent can do and check in one sitting: Size `S` (about 15 minutes) or `M` (about an hour). `L` is not allowed on a leaf; split it. A parent groups its substeps and carries only the rollup fields (What, Why, Check, Door, Covers). Order by risk first, then dependency; a step may depend only on steps above it, which also rules out cycles, and never on its own parent (a parent finishes only when all its steps do). A `Depends on` written on a parent holds every one of its steps back. Plan order is the dispatcher's priority: when several steps are ready, the one written first starts first.

**Make it swarm-ready.** The plan will be run by one agent or by twenty, and the number is decided later, so it must not assume one. `plan-run.sh` hands out the steps: it never starts a step before its dependencies are finished, never runs two steps together that write the same path (a `(write` mark on a backticked path in Touches is what it reads), and holds every one-way door until the user approves it. So:
- Every leaf is a complete work order. A worker is given `plan-run.sh order`: the project folder, the Goal, Current state and Baseline, the text of the criteria its step covers, the assumption rows it names, its parent steps, what its dependencies reported, the brief's Don't touch, and that one step; it has no memory of this conversation. Nothing in a step may say "as above", "as discussed" or "like step 2" without restating it.
- Split work that has no real dependency so it can run side by side; never add a dependency just to sound orderly, and never leave a real one out. A dependency exists when a step reads something another step produces.
- Mark every file a step changes with `(write` in Touches, exactly, in backticks, one path per item (items joined by ` · `). A path ending in `/` is a folder and collides with every file inside it. A step that writes a file nobody declared can collide with a parallel one.
- Shared things that are not files go in Touches the same way, with `(write)`, so two steps that need one of them never run at once: `` `port:8765` `` (a server on a fixed port), `` `browser:pane` `` (one shared browser), `` `db:orders` `` (a table a check resets), `` `git:worktree` `` (a check that runs the whole suite and would see other agents' half-written files). A step that needs a running server says so in Needs and starts or checks it itself; it never assumes an earlier step left one running.
- Two steps that write the same path need a dependency between them, or a line in both saying why either order works; the checker warns otherwise.
- Prefer many small steps with small Touches over a few big ones: more steps ready at once is what lets a bigger swarm go faster. Do not invent steps to fill a swarm.

Give every step a rollback boundary. In a git repo each step ends with a local commit of only its own paths once its check passes (`git add -- <paths>` first, since a new file is untracked and a bare commit of it fails, then `git commit -m "step <id>" -- <paths>`; never `git commit -a`, which sweeps up other agents' half-done files), so "If it fails" undoes only that step's own commit (`git revert <sha>`) and never earlier good work in the same file. Never write `git checkout <file>` as the undo of a file another step also writes: the checker refuses it. Outside a repo, the step starts by copying what it will change. A step that writes evidence or any record states the exact line format, and a step that names a new element, file or symbol names it exactly, so the next step can rely on it.

A check that already passes today proves nothing, so its `today:` must differ from its `expect`. When the honest check is already true (a width comparison on a page with no viewport tag is true by accident), join it with a second condition that is false today. A check that reads state an earlier step left behind (a stored value, a seeded row, a cache) clears that state first or uses a fresh value, so stale data cannot make it pass. Every behaviour a step adds appears in the tests-first step as a case: if step 2.2 rounds, floors or clamps, step 2.1 has the case that fails without it. Never narrow the user's goal inside a step (a limit, a format, a range nobody asked for): a restriction is an Assumption row, not a quiet default. When the project's notes or the baseline show more than one runtime on the machine (two Node versions, two Python versions), the plan names the exact interpreter and writes commands in the form that works on both.

For code, write the check first: when a test framework exists, the step's first action is the failing test, and the Check says what it shows today (red), so a pass means something. A check that expects a failure (the tests-first step itself) is false forever once the next step lands, so it also says what it shows after that step: `` `node --test test/calc.test.js` -> expect failures mentioning `calc.js`; after 2.2: 0 failures; today: no `test/` folder ``. Then a final reviewer can re-run every check. A `look:` check gives the exact console expression or measurement, not a description.

Every leaf carries all of these fields, in this order. None is left out; where the honest answer is "none", write `none` and why.

- **What:** one or two sentences: the change, in plain words.
- **For the AI:** how, in at least 15 words and as long as it takes: the exact files, functions, commands and URLs; the approach; the traps; what must stay untouched; the order of actions inside the step. A fresh agent needs no further question.
- **Why:** which criterion or later step it serves, and what breaks without it.
- **Touches:** exact paths, symbols, tables or services, each in backticks and marked read or write, one per item. This is what makes lanes honest.
- **Needs:** everything this step requires to be done the best possible way. Dry-run the step in your head: what does the agent open, run, call, sign in to, wait for, or need to decide? Each need is `kind: exact name`, joined by ` · `. Kinds: `info` (facts or decisions only the user has), `access` (accounts, hosts, repos, permissions; the name of a credential, never its value), `files` (inputs, assets, data, references and where they come from), `tools` (CLIs, packages, MCP servers, skills, models, browsers, with versions that matter), `environment` (folders, branches, ports, test data, a clean state), `approvals` (what needs a yes first), `time` (slow, queued or rate-limited things). Or `none`.
- **Depends on:** step ids above it, or `none`.
- **Produces:** what later steps consume from this one: a file, a value, a running state. Say where it lands.
- **Check:** a command in backticks, then `-> expect <exact result>; today: <what it shows now, or n/a, new>`. A binary pass/fail an outsider can run: a command and its result, a URL and what it must show, a viewport and a measurement. A step whose check is a look writes `look: <what, at what size>` and says so. Prefer a deterministic check (test, type check, lint, an exit code) over a look. "Works well", "correctly" and "as needed" cannot fail; the checker refuses them, and refuses an `expect` equal to its `today`, an empty `today`, and a command such as `true` or `echo` that passes whatever happened.
- **Edge cases:** `input -> result` pairs for the nasty ones: empty, zero, negative, huge, duplicate, unicode, concurrent, offline, denied, a second run. Or `none: <why>`.
- **If it fails:** the way back (the exact undo), the stop condition (when to stop trying: a check failing twice the same way), and what to ask the user.
- **Door:** `two-way` (undoable: a draft, a local edit) or `one-way (approver: <who>)` (send, publish, delete, deploy, pay, migrate). Every one-way door names its approver.
- **Covers:** the criteria it moves (C1, C3), or `none` with the reason (it is a spike, or an Offer).
- **Size:** `S` or `M`, exactly (`plan-run.sh cost` totals them per model).
- **Complexity:** `low`, `medium`, `high` or `extreme`, then ` — <why>`. Low: mechanical, well specified, one file, a deterministic check. Medium: several files or a subtle detail, but the check catches a slip. High: design judgment, security, money, cross-file reasoning, a check that cannot fully catch a mistake. Extreme: the most demanding work and any analysis, audit or independent judgment of finished work.
- **Model:** `Sonnet 5.5`, `Opus 5.5` or `Fable 5.2`, then ` — <why>`. These names live in one place, the `MODELS` line of `plan-check.sh`; `bash ~/.claude/hooks/harnessoperator/plan-check.sh models` prints the current ones. The cheapest model that can pass the step's Check; escalate only for a stated reason. Low is Sonnet; medium is Sonnet or Opus; high is Opus (Fable for analysis); extreme is Fable. The checker refuses a mismatch. Token cost follows the plan: most steps should be Sonnet.

One field is optional:

- **Context:** the `path:line` ranges the agent reads first, in backticks (`` `index.html:1-4` ``). When a step has it, its work order carries only the Current-state findings that mention those paths, so a big plan does not hand every agent every finding.

A step that is good looks like this (a compact example):

```
### 2. Reject an empty bill instead of printing NaN
- What: an empty, zero or negative bill clears the result and shows a one-line hint.
- For the AI: in `index.html`, inside the click handler (around line 5), read `Number(bill.value)`; if it is not finite or is below 0.01, set `#out` to `Enter a bill above 0` and return before any arithmetic. Add the failing test first in `test/calc.test.html`. Do not touch the tip percentage storage in step 3.
- Why: C1 shows amounts to two decimals; today an empty field prints `NaN`, which a visitor reads as a bug.
- Touches: `index.html` (write, lines 4-6) · `test/calc.test.html` (write)
- Needs: tools: a browser that can run the test page · files: `index.html`
- Depends on: 1
- Produces: `#out` is always either three amounts or the hint, never `NaN`.
- Check: `node test/run.js | grep -c NaN` -> expect 0; today: 1
- Edge cases: bill empty -> hint · bill -5 -> hint · bill 0.001 -> hint · bill 1e9 -> amounts in plain digits
- If it fails: `git revert` this step's own commit; stop after two failures and ask whether 0.001 should count as a bill.
- Door: two-way
- Covers: C1
- Size: S
- Complexity: low — one function, the test pins the behaviour
- Model: Sonnet 5.5 — mechanical once the cases are listed
```

## 5. Look back from the end

- **Pre-mortem.** It is two weeks later and the plan failed. At least five reasons, each `- <how it failed> — signal: <the early sign> — step: <the step id that catches or prevents it>`. Include the dull ones (a baseline failure blamed on the change, a credential that expired, a second run that duplicates data).
- **Coverage.** A table criterion -> steps. A criterion with no step, or a step with no criterion, is fixed or explained.
- **Rejected:** alternatives, one line each, with why. **Out of scope:** the brief's, plus what the plan deliberately skips.
- **Critical path:** the longest chain of dependent steps, by id, with its total size. Put it under the Coverage table.
- **Dispatch preview:** run `bash ~/.claude/hooks/harnessoperator/plan-run.sh waves "$d/PLAN.md"` and read it. Wave 1 is what a swarm can start at once; steps that write the same path are put in different waves, and the last line, `widest: N`, is how many agents can be busy at the same time, so a larger swarm than that gains nothing. If the plan is one long chain, ask whether it really has no independent work, then put the answer in the Premise check. `bash ~/.claude/hooks/harnessoperator/plan-run.sh cost "$d/PLAN.md"` counts the steps per model and size; show the mix (for example 9 Sonnet, 4 Opus, 1 Fable). Neither command creates anything.

Keep the plan proportionate: about twelve top-level steps at most. Over that, the goal is two goals: say so and plan the first.

## 6. Save it, then let a script judge it

Archive any earlier plan as a copy and print the path:

`d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh); [ -f "$d/PLAN.md" ] && cp "$d/PLAN.md" "$d/PLAN-$(date -r "$d/PLAN.md" +%F_%H%M%S).md"; echo "$d/PLAN.md"`

The first draft is written whole with the file-write tool (never a heredoc). A change to an existing plan is made with edits to the file in place, never by writing it again: rewriting costs the whole plan in output and risks dropping text.

The shape, sections in this order:

```
# Plan — <project> — <YYYY-MM-DD HH:MM>
- brief: <absolute path or "none">
- definition: <absolute contract path, from done-contract.sh path>
- folder: <absolute project root, where every relative path in the plan lives>
- status: draft | approved
- format: 2

## Goal
"<the user's words, quoted>"

## Premise check
## Current state
- <finding> — <source> (checked | inferred)
## Baseline
- `<command>` -> <result, exit code>
## Assumptions
| id | assumption | verify by | cost | status |
## Steps
### 1. <Title>
- (the parent's fields) …
#### 1.1 <Title>
- (every leaf field above)
## Coverage
| criterion | steps |
## Pre-mortem
## Rejected
## Out of scope
## History
- <YYYY-MM-DD HH:MM> — drafted by /plan
```

No secret values anywhere. The folder is outside the repo, so the plan is never committed.

Then run the checker and fix every defect it prints until it exits 0:

`bash ~/.claude/hooks/harnessoperator/plan-check.sh check "$d/PLAN.md"`

It reads the definition from the header's `definition:` line, so the same check works from any later session (the session-keyed `done-contract.sh path` does not). It refuses a missing field, section or header line, an empty Goal, Current state or Baseline, a check with no expected result or no "today", a check whose `today` equals its `expect`, a check that cannot fail, a vague word in a check, a one-way door without an approver, a dependency on a later step or on the step's own parent, a written path with no backticks, a leaf whose size is not S or M, an uncovered criterion (a parent alone does not cover one), a pre-mortem line with no signal or repeated, `git commit -a`, and an undo by `git checkout` of a file another step writes. It warns about two steps writing one path with no dependency between them. It is not a review; it only makes the review worth doing. Never answer it by weakening a field to a placeholder.

## 7. Dry-run the needs

`bash ~/.claude/hooks/harnessoperator/plan-check.sh needs "$d/PLAN.md"` prints every need merged, with the steps that use it; a file a step creates (`(write, new)` in its Touches) is marked `produced by <id>` and is not something to gather. This is the list `/prepare` will gather. Read it as the person who has to provide it: anything missing here will stop the work later (a key, a file, a decision, a port, a tool), so add it to the step and run the checker again.

## 8. Cold read (skipped by `quick`)

Start a fresh subagent that knows nothing of this conversation, with only these paths: `PLAN.md`, `BRIEF.md`, the definition and the project folder. Its task: act as the agent who must carry the plan out tomorrow. Read-only; change nothing. Report, with step ids: every question you would have to ask the user; every step you could not start from the text alone; every check you could not run, and why; every need that is not in the Needs line; every file or symbol the plan names that does not exist. Fix each finding in the plan. A question only the user can answer becomes an open question. Run the checker again.

## 9. Hostile review (skipped by `quick`)

Start a second fresh subagent on the strongest model available, and a different one from this session's if you can (a reviewer of the same family grades on a curve). Brief it: "Assume this plan has flaws and find them. Read-only." Ask for: a criterion that could be marked met while the real goal is not; a check that would still pass if the step were wrong; a hidden assumption; a missing step; a wrong order; a step too big for one sitting; a one-way action with no gate; a step whose Model is too weak for its Check (or needlessly strong and costly); two steps that write the same file with no dependency between them; a step that is not a complete work order for an agent with no memory; a claim in Current state that the code contradicts. Each finding names the step id and what it saw, not an opinion. You decide which hold: fix those, and write one line each under History for the ones you reject, with the reason. At most two rounds; then the plan stands.

## 10. Show it and stop

Do not paste the whole file. Show, compactly:

- the premise verdict and the baseline in one line each;
- the spikes, the critical path, the waves (how wide the widest is) and the model mix;
- one line per step: `id · title · size · model · wave · door · covers`;
- what the checker, the cold read and the hostile review found, and what changed because of them;
- the top three risks, the open questions (at most three, each with the default you would pick), and the plan's path.

Then one line: "Approve the plan, or change anything?"

**Stop and wait.** Silence, a question back, or "interesting" is not approval: answer it and wait again. Changes: apply them (keep ids, add a History line quoting the user's words), run the checker, show what changed, stop again.

On a clear yes: set `status: approved`, add a History line quoting the user's words, and end with one line: "Next: `/prepare` gathers everything the plan needs and, on `go`, runs it one step at a time through the dispatcher; `/swarm <N>` runs it with N agents at once. Every step runs on its own model either way." Start no step and gather nothing here. Building starts only after `/prepare`, or the user saying to skip it.

Rules:
- The user's words are quoted, never strengthened. Never put your preference in as their requirement.
- Every claim about the project has a source or is marked `UNVERIFIED`.
- Exact paths, commands and URLs. Never merge, deploy, publish, send or spend as part of planning.
- If the checker or a reviewer cannot run, say so in the plan's History; never claim a gate that did not run.
