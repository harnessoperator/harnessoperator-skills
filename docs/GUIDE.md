# Harness Operator Skills: the guide

**Agents forget, guess and over-claim.
These skills make them remember, ask and prove.**

This is the long-form companion to the [README](../README.md): what every skill is for,
fourteen situations where they change the outcome, and why they are worth running if you
operate AI coding agents all day. Install and configuration details stay in the README.

22 commands · 5 hooks · 578 black-box tests · CI on Ubuntu and macOS · needs only bash and jq

---

## The problem: long sessions fail in a few repeatable ways

Skill alone doesn't keep a long agent session on track. What does is how the session
handles its own memory, scope and claims. These are the failures operators keep fixing
by hand, and the skill that takes each one over.

| What goes wrong | Skill | What changes |
|---|---|---|
| Context fills up, the session compacts, and the summary loses the exact stopping point and the branch nobody pushed. | compact · `/checkpoint` · `/summary` · `/compact-check` | Every compaction leaves a checkpoint on disk and keeps the raw transcript. The next context is told where both are. |
| The agent builds the wrong thing, or the right thing with the wrong priorities. | `/brief` | The task, your focus and "done means" are confirmed in one read before work starts. |
| A session opens in a folder of 400 repos and starts editing the wrong one. | project picking | It settles which project it's working on before the first edit. |
| "Tests pass", "deployed", "merged" get said without being checked. | evidence gate | A claim with no check this turn sends the agent back once to prove it. |
| You type the same correction again next week. | `/lesson` | The correction becomes one rule, in your words, filed in one place. |
| A choice settled three sessions ago comes back as a fresh question. | `/decision` | An append-only log, named at every session start. |
| You staff subagents by writing a paragraph each time. | `/swarm` | One line, with a fixed model mix and a reviewer. |
| The knowledge exists (a skill, a rule, a past project) and the agent never finds it, or picks the one that only looks right. | `/router` | Every item is described once on a card; situations say which cards serve which need; the agent reads five cards, not the source. |
| Instructions that load at every start pile up, contradict each other and go stale. | `/context-audit` | What loads is measured, its faults are proven, and fixes are applied only on your approval. |
| A hook breaks silently and nobody notices for weeks. | `/doctor` · `/cure` | Every way the setup breaks is checked in one command, and each fix is a tested, backed-up step. |
| The project shipped, and months later its site, docs and dependencies are quietly out of date. | `/upkeep` | What decayed is measured, worst first, and repaired in small batches. Leftovers are archived with an undo. The next session says when the check is due. |
| Everything is a priority, or the plan was written once and never read again. | `/roadmap` | Three items in Now, each with its evidence and a "done when". What nobody would argue for today is let go. |
| The work is "almost done" for days, and the last steps (merge, deploy, check it live) get lost. | `/define-done` · `/is-done` · `/done` | Done becomes a list of checks with owners. The gap is measured, and "done" is said only when nothing is left. |
| A hard job worked, and the next one like it starts from zero. | `/distill` | The path that worked, dead ends included, becomes a skill built from the session's own evidence. |
| You ask for something great and get the safe, predictable version. | `/try` | The sensible answer is named and refused. The bold version is built for real, in a worktree of its own. |
| You want to know where a project could go, not just how to polish it. | `/adventure` | Many agents, each sent somewhere far from the ten obvious ideas, ranked by a reviewer who opened every result. |

## Where they fit: one session, start to resume

| Stage | Skills | What happens |
|---|---|---|
| **Open** | startup pointer · project picking · decision count | The session is told where the last checkpoint is and how many decisions are in force. In a workspace folder, it settles the project first. |
| **Agree** | `/idea` · `/brief` · `/define-done` · `/plan` · `/prepare` | Task, focus and checkable "done means", confirmed before any code, or defined mid-session in one sentence. |
| **Build** | `/swarm` · `/lesson` · `/decision` | Fan out across agents. Corrections become rules. Choices are logged. |
| **Explore** | `/try` · `/adventure` | Step off the safe path: one bold build, or many at once, each in its own worktree and never merged. |
| **Freeze** | `/checkpoint` · `/compact-check` | A verified record, then a three-line answer: compact now, and is it safe? |
| **Survive** | compact hook | The summary is saved and checked, and the raw transcript is kept. |
| **Continue** | `/summary` | Done, in progress and not started, checked against live git state. |
| **Finish** | `/is-done` · `/done` | Measure the gap to done now, then close the agent's part and prove it. |
| **Keep** | `/distill` | A job that worked becomes a skill, so the next one starts where this one ended. |
| **Maintain** | `/doctor` · `/cure` | Find what is broken in the setup, then fix it safely and check again. |
| **Look after** | `/upkeep` · `/roadmap` | Between the big pieces of work: keep what shipped true, safe and tidy, and decide what comes next. |

The **evidence gate** runs at every stop of every turn. No claim of "passes", "live" or
"merged" gets through without a check run after the last code edit.

---

## Every skill: what it does and why it's different

### Remember: state lives in files, not in the context window

#### compact (automatic)

Hooks around every compaction, manual or automatic. **PreCompact** keeps the full raw
transcript as a hardlink. **PostCompact** saves the summary as a dated checkpoint plus
`latest.md`. **SessionStart** points the fresh context at *its own* checkpoint.

- Summaries must have In progress, Not started, State of the world and Resume here. A
  missing one is filled by the hook (from Pending Tasks, Optional Next Step and live
  git) and marked `FILLED`; only one it can't fill marks it `INCOMPLETE`, with a warning.
- One folder per project, outside the repo, readable only by you.
- Always exits 0, so a failure can never block a compaction.

**What's different:** compaction usually loses things without saying so. Here nothing is
lost, because the transcript is kept and the next context is told where it is.

#### `/checkpoint [focus]`

Writes a structured, verified `CHECKPOINT.md`: goal, done (with how each item was
verified), in progress (with the exact next command), not started, decisions, gotchas,
state of the world, and where to resume.

- Runs `git status` and finds unpushed branches before it writes. Anything it didn't
  check is marked UNVERIFIED.
- Moves the previous checkpoint to a dated file first, so the history stays.
- Copies its decisions into the decision log.

**What's different:** it records what *is* true, not what was planned.

#### `/summary [all | focus]`

Done, in progress and not started, rebuilt from the latest checkpoint and checked against
the repo as it is now. `/summary all` is one table covering every project.

- Reports **drift**: what the checkpoint says against what git shows now.
- Writes a checkpoint first if none exists.

**What's different:** it replaces the long "summarise what's done, in progress and not
started" prompt with one word, and checks the answer.

#### `/compact-check`

Answers two questions in three lines: is the context big enough to be worth compacting,
and would compacting right now lose anything?

```
COMPACT: soon — context ≈142k of 200k (71%)
SAFE NOW: no — 2 agents running; api has 3 uncommitted files
DO FIRST: wait for the agents, /checkpoint, then /compact
```

**What's different:** it measures the context from the token usage the API reported,
instead of guessing. It also lists the uncommitted and unpushed work in every repo the
session touched. It changes nothing.

### Agree: settle what the work is before it starts

#### `/idea <idea>`

The starting point for new work. You describe the idea in your own words; the agent
researches it (the code, the decision log, official docs and other primary sources, prior
art), writes a plan and proposes what done means, then stops.

```
/idea let customers pay in instalments
```

- Asks only what changes where the research goes: at most three questions, each with a
  default. Everything else is an assumption you can veto.
- Every finding names its source and says whether it was checked or inferred.
- Nothing is written or built until you approve. On approval it saves the brief (with the
  plan) and the definition of done in exactly the shapes `/brief` and `/define-done` use,
  so `/is-done`, `/done`, `/checkpoint` and the hooks work on them unchanged.

**What's different:** an idea becomes a researched plan and a checkable finish line in one
round trip, and you agree both before any code is written.

#### `/plan`, then `/prepare`

After the idea and "done" are agreed, `/plan` writes the work down step by step, and
`/prepare` gets everything in place before the first step starts.

```
/plan
/prepare
```

- `/plan` reads the real code and runs the project's own checks first, so the plan starts
  from a measured baseline. It tests the premise, lists what the plan bets on, and puts the
  riskiest unknown first as a spike. Every step then carries the same fields: exact files
  (read or write), **needs**, dependencies, what it produces, a binary check that says what it
  shows today, edge cases, the way back, a one-way or two-way door, the criteria it moves, a
  size, a complexity and the cheapest model that can do it (Sonnet 5.5, Opus 5.5 or Fable 5.2).
  A script refuses a plan with a gap, then a cold-reading agent and a hostile reviewer attack
  it, and it stops for your approval.
- An approved plan runs with any number of agents: `/swarm 8` takes the plan's steps in
  plan order (riskiest first), at most eight at a time, each on its own model, never before
  its dependencies and never two on the same file or shared port. Each agent gets a complete
  work order (`plan-run.sh order`): the project folder, the criteria its step moves, the
  assumptions it names, its parent steps, what its dependencies reported, Don't touch and the
  commit rule. A one-way step waits at `GATE` until you approve it; a failed step or a refuted
  spike ends the run with `BLOCKED` instead of a silent wait. Every claim, result and retry
  goes into `PLAN.run/log.tsv`, and a plan changed mid-run is refused until `rebase`
  re-opens only the steps whose text changed.
- `/prepare` refuses an unapproved plan. It merges the needs of all steps into one list,
  checks each against the machine (files, commands, tools, keys by name only), adds the run's
  own needs (a clean tree, each model, every one-way door's approver), and shows what is
  yours to provide, what it can prepare, and what waits on others. You change the list; on
  `go` or `start` it prepares its own items, asks first before downloads, system-wide
  installs or anything that spends money, then runs the plan one step at a time through the
  same dispatcher, each step on its own model. `prepare only` stops before it.

**What's different:** nothing starts with a missing key or a check that cannot run. Needs are
found up front, once, instead of one blocked step at a time.

#### `/define-done [goal]`, `/is-done`, `/done`

One definition of done per session, as checks anyone can run: each criterion has a check,
an owner (agent, you, or a third party) and a step on the ladder from built to live,
proven on live and closed.

```
/define-done make this project work great on mobile
/is-done
/done
```

- `/define-done` proposes and carries on; it asks at most three questions, each with a
  default.
- `/is-done` runs every check now, writes the evidence into the definition, lists what is
  left and whose move it is, and stops.
- `/done` does the agent's part, proves every criterion again and closes the records. It
  never says "done" with a gap; `force:`, `waive C<n>:` and `drop:` close with your reason
  on record.

**What's different:** "almost done" becomes a list with owners, and the last steps (merge,
deploy, check it live, tidy up) stop getting lost.

#### `/brief [task and/or focus]`

Reads just enough of the code to name real files and checks, then writes the task back as
a brief: task and focus quoted, goal, checkable **done means**, in and out of scope, don't
touch, assumptions, and only the questions that block.

```
/brief UI is the most important part
```

- A focus decides what gets done first and checked hardest. Everything else is still done
  properly.
- Enforced, not just written: a hook refuses edits to the paths under "Don't touch", and
  the evidence gate holds "done" to the commands under "Done means".
- Waits for "Go". Saved beside the checkpoints, so a compacted session is pointed back at
  it.

**What's different:** a misunderstanding costs one message, not an afternoon. "Done"
means something you can check.

#### project picking (automatic)

A session opened in a folder holding two or more git repos is told it's in a workspace,
not a project. Before the first edit or command it settles which project the task is for.
It takes the project from your message, or asks in one line and offers the five most
recently active repos.

- It then works from inside that project, so the project's `CLAUDE.md` applies.
- Its checkpoints land in that project's own folder.

**What's different:** without it, a session in a big workspace folder starts on whichever
project it guesses.

### Prove: a rule asks, a hook makes it happen

#### evidence gate (every stop)

A `Stop` hook. When the final reply claims tests pass, something is deployed, merged,
pushed, fixed or builds, it checks that this turn ran something that shows it, after the
last code edit.

- Code, quoted words, negated or hedged sentences, and turns that relay subagents' work
  claim nothing.
- One nudge, never a loop. The agent proves the claim, marks it UNVERIFIED, or names the
  earlier turn that proved it.
- Replayed over 408 real turns, it blocked 4, all of them claims made from memory.
- **Done gate, records only (v3, first week).** When a reply calls the work done while this
  session's open definition of done still has unticked criteria, the gate writes one line to
  `done/gate.jsonl` beside the definition: the words that claimed it, the open criteria and
  whether the turn edited code. It blocks nothing yet. After a week of these lines, blocking
  comes as an opt-in per session.

**What's different:** "verify before you claim" stops being a hope written in CLAUDE.md
and becomes a check that runs every time.

### Learn: say it once, it stays said

#### `/lesson [correction]`

Turns a correction into one rule, with its **why** and **how to apply it**. It is filed
once: in global `CLAUDE.md`, the project's `CLAUDE.md`, or memory, depending on how far the
rule reaches and how long it holds.

- Searches every existing rule first. A duplicate is strengthened instead of added again,
  and a conflict goes to you.
- Never strengthens your words: "prefer" stays a preference.
- `/lesson mine` finds the corrections you never filed. It scans past session
  transcripts for messages that read like corrections, groups the repeats, drops the ones
  a rule already covers, and files only the ones you pick.

**What's different:** rules don't pile up as near-copies that slowly contradict each
other, and a correction becomes a rule even if you forgot to type `/lesson` at the time.

#### `/distill`: finished work becomes a skill

A lesson keeps one correction. `/distill` keeps a whole way of working: after a hard job
is done, it turns the job into a skill that does the same kind of job again from a
different starting point.

- A script reads the saved sessions, checkpoints and decision logs for the work and writes
  a small evidence pack: what you typed, what ran, what was rewritten most, what failed.
- The model rebuilds the path that worked, sorts every value into constant, input, choice
  or accident, and agrees the list with you.
- It writes the skill with its stages, checks, scripts, gotchas and provenance, and proves
  it with a package check and a cold read by a fresh subagent.
- `/distill update <name>` folds each later run's experience back in.

**What's different:** the skill is built from evidence of what happened, dead ends
included, not from the model's memory of a long session, and it has to survive a reader
who never saw that session.

#### `/decision [choice]`

A per-project, append-only `DECISIONS.md`. Each entry records what was decided, who
decided it, why, what was rejected, and what it applies to.

```
## D1 — Name the command /compact-check
- Decided by: user
- Rejected: /docompact, /shouldcompact
```

**What's different:** every new session is told "N settled decisions" before it reopens
one. "Decided by" must be true, so the model can't pass off its own preference as yours.

### Scale and tune: more agents, and a cleaner start for each one

#### `/swarm N [task]`

Splits a task across N subagents with a fixed mix: ⅔ Sonnet for sweeps, mechanical edits,
tests and docs, and ⅓ Opus for design, tricky logic and security. From N = 7 there is one
Fable reviewer per 10 agents.

- Agents that would edit the same files are merged or put in separate worktrees.
- Reviewers see the workers' output, never the orchestrator's conclusions.
- When the task has fewer real pieces than N, it uses fewer agents rather than inventing
  work.

**What's different:** one line replaces the staffing paragraph, and every swarm includes
a review that isn't anchored to the orchestrator's view.

#### `/context-audit`

Audits everything that loads before your first message: CLAUDE.md files, the memory
index, hook output, skill listings, MCP instructions.

- A script measures sizes and proves faults: files cut off on load, links to missing
  memory notes, dead paths, stale "LIVE" claims.
- The model then judges contradictions, rules in the wrong file and vague rules. A
  duplicate is reported only after a content diff, never because two names are alike.

**What's different:** these files are read at the start of every session. Cleaning them
up improves every later session, not just one.

#### `/router [need | build <source>]`: Agentic Knowledge Routers

A model knows only what its environment tells it. When the environment holds more
knowledge than fits in a context (hundreds of skills, a research database, every past
project), the agent either never looks or picks by a title. Retrieval over chunks helps
when the answer is a passage. It does not help when the question is "which of these 300
things is the right one here".

- Each knowledge type gets its own router. Each item gets one card: what it is, when to
  use it, when it only looks right and what to use instead, and the words people really
  use to ask for it.
- A short list of situations joins how people ask to what the items are called. The
  agent reads the situations, picks by meaning, and gets five cards back.
- It chooses among the five by their `use when` and `not when` lines, opens only the one
  it chose, and says so when the source does not hold the answer.
- `/router build <source>` counts the items, collects real needs first, writes the cards
  and situations, and proves them: a script check, the needs as evals, a held-out set that is
  never fixed against, a blind agent, and a second agent that guesses what people would
  type for ten items.

**What's different:** the describing is done once and the routing on every question, so
the description is treated as the product. `router.sh check` refuses a card whose own
example asks lead somewhere else. A miss in real use becomes an eval and a card fix,
never a longer prompt.

#### `/try <idea>`

The one skill that asks for less caution. It names the sensible answer and refuses it,
studies the subject until it finds something surprising, picks the boldest direction it
can make real, and builds that, starting with the thirty-second moment that makes
someone stop and look. It always runs as a subagent on the strongest model at the highest
effort, in a git worktree of its own.

- Style rules are suspended: smallest diff, house patterns, literal scope.
- Safety rules are not: your existing work, secrets, and anything that publishes, deploys,
  merges, spends or deletes.
- The report says what is real, what is stubbed, which rules it broke on purpose, and how
  to throw the result away.

**What's different:** "be creative" in a prompt gets a slightly nicer version of the usual
answer. `/try` forbids the usual answer, demands a moment you can see, and keeps the risk
inside a worktree, so being bold costs you nothing.

#### `/adventure N [what to push]`

`/swarm` with `/try` inside every worker: an army of agents pushing the project into
territory that is not anyone's first, second or tenth thought.

```
/adventure 10 the onboarding flow
```

- **The obvious goes first.** Before anyone starts, the session writes the boring answer and
  the ten improvements anyone would list. That is the forbidden list. No worker may deliver
  one of them, or a polished version of one.
- **One territory per worker,** as far from the forbidden list, and from each other, as it can
  get: ten times more, the assumption nobody checks, upside down, stolen from another field,
  alive, a different user or medium. Opus takes the territories most likely to hit a wall,
  Sonnet the ones that are wild in concept but buildable.
- **Every worker is a full `/try`.** Its brief is the try section of `commands/try.md`, read
  fresh each run, so the two skills never drift apart. Highest effort, own worktree.
- **Fable judges, from evidence.** After every worker reports, it opens each result itself,
  strikes the safe ideas in costume, checks every "real or not" claim against the code and
  ranks the rest by daring × realness.
- You get a ranking, the forbidden list (so you can still ask for the safe version) and one
  command that removes every worktree. Nothing is merged.

**What's different:** asked for ideas, one agent, or ten parallel ones, gives you the same
first few ideas in different words. The forbidden list removes those before anyone starts,
the territories keep the agents apart, and the reviewer throws out whatever slid back to
safe ground. What is left is the map of where the project could go, each point built well
enough to open.

**Why it costs what it costs:** every worker runs at the highest effort. Use it when the
direction matters more than the price of one afternoon of agents, not for routine work.

### Maintain: find what's broken, then fix it

#### `/doctor` then `/cure`

Hooks fail silently by design, since a hook must never break a session. That means a
broken install looks exactly like a working one. `/doctor` checks every way this setup
breaks and only reads:
- jq is present and `settings.json` is valid JSON;
- each hook is installed, executable, current and wired exactly once;
- each hook passes a smoke test, and the commands and compact instructions are in place;
- no gate is switched off, and no other hook points at a script that's gone;
- this project's last checkpoint is complete and its brief isn't weeks old.

Each problem comes with its fix, labelled **safe**, **ask** or **manual**.

`/cure` runs the checks again and applies the fixes:
- **safe** ones without asking;
- **ask** ones after one yes (`/cure all` means yes to all of them);
- **manual** ones it spells out for you instead.

Every fix is one tested operation in `cure.sh` that backs up what it changes, never a hand
edit of your settings. `/cure` then runs `/doctor` again and shows each problem
before → after.

**What's different:** "is it even running?" gets an answer in one command, and the repair
can't make things worse. A fix only counts once the second check says OK.

### Look after: the project, months after it shipped

`/doctor` looks after the harness. These two look after what you built with it.

#### `/upkeep [fix | setup | all | retire]`

Software that nobody touches still goes wrong. A dependency gets a known hole, a certificate
runs out, the README names a file that moved, the website quotes the numbers of two releases
ago. A study of over 3,000 GitHub projects found that 28.9% of the most popular ones
[named code in their docs that no longer existed](https://link.springer.com/article/10.1007/s10664-023-10397-6).
None of it raises an alarm.

- **One profile per project** says how much care it needs (active, stable, paused,
  archived), which facts are repeated where, which sites and runtimes it depends on, and
  which social profiles or listings describe it.
- **A script measures.** Work on no remote, advisories, support dates, dead links and paths
  in the docs, each fact against its source, pages that do not answer, domain and certificate
  dates, failing CI, unanswered issues, leftovers. What it did not check, it says.
- **The model reads what a script can't:** do the README, the home page and the profiles
  still describe the same product, and is it the one that exists today?
- **`/upkeep fix` works in a fixed order:** save, security, technology, truth, leftovers,
  public. One kind of change per commit. New package versions wait 7 days unless they fix a
  hole. Anything bigger than an hour goes on the roadmap.
- **Nothing is deleted.** Branches and files are archived, and each step prints its undo.
  What cannot be proven merged or copied elsewhere stays where it is, and the reason is given.
  Publishing, posting and paying stay with you.

**What's different:** a cleaning day happens once. This is a loop: each check is compared with
the one before, and a session opened in an overdue project says so. And the facts check finds
the mistake nobody looks for: the same number, right in one place and wrong in four.

#### `/roadmap [add | start | ship | drop]`

One `ROADMAP.md` in the repo: Now, Next, Later, Not doing, Shipped. Items are problems with
their evidence, never features with a date.

- The limits are checked by a script: three items in Now, a reason and a "done when" on each,
  a review date, nothing in Later for more than 180 days without a new argument.
- A review gathers what is new (unfinished work in checkpoints, issues, upkeep findings) and
  proposes moves. You decide.
- `start` hands the item to `/brief`; `ship` asks for proof first.

**What's different:** most roadmaps fail by growing. This one is built to let go: an important
problem comes back by itself, and the refusals stay written down with their reasons.

---

## Fourteen use cases where they make the biggest difference

Each case is a common situation, what usually happens, and what changes with the skills.

### 1. The refactor that compacts twice
*compact · `/compact-check` · `/checkpoint` · `/summary`*

A three-hour migration across forty files. The context fills up halfway through, and
again near the end.

- **Without:** the second summary says "migration mostly done". The branch with the last
  six files was never pushed, and an approach that already failed gets tried again.
- **With:** `/compact-check` says *not safe yet: 3 uncommitted files*. After
  `/checkpoint` and the compact, the new context is pointed at its checkpoint and the full
  transcript. `/summary` reports the unpushed branch as drift.
- **Gain:** the stopping point, the failed approaches and the unpushed branch all make it
  through the compact.

### 2. Monday morning across twelve projects
*`/summary all` · startup pointer · project picking*

An operator runs agents on a dozen repos from one workspace folder. Last week's sessions
are long gone.

- **Without:** open each repo, scroll through old sessions, and ask each agent to rebuild
  what happened from git log.
- **With:** `/summary all` gives one table: project, checkpoint age, what's in progress,
  next step. A new session in the folder names the newest checkpoints, settles the
  project, and works inside it.
- **Gain:** a portfolio stand-up in one command. Every session starts in the right repo,
  with that repo's rules.

### 3. "All tests pass" that nobody ran
*evidence gate*

The agent edits a file after its last test run, then reports "fixed, all tests pass".

- **Without:** you believe it, merge, and CI fails. The tests passed against the code as
  it was before the last edit.
- **With:** the gate sees the claim, sees no test run after the last edit, and sends the
  agent back once. It re-runs the tests and quotes the result line, or marks the claim
  UNVERIFIED.
- **Gain:** claims you can act on. Every false alarm seen in real use has become a
  regression test.

### 4. A UI-first feature
*`/brief`*

"Add a booking flow", where what matters most is how it looks and feels.

- **Without:** the agent spends its effort on the API, writes a perfect schema, and ships
  a form that just about works. You find out at the demo.
- **With:** `/brief UI is the most important part`. The brief says the UI comes first and
  gets checked hardest, lists done-means as screenshots at phone and desktop widths, and
  puts the API rework out of scope. You confirm it in one read.
- **Gain:** the effort goes where you care most, and "done" is checked against what you
  agreed.

### 5. A correction that sticks
*`/lesson`*

For the third time: "open the PR, never merge until I say so".

- **Without:** you add yet another line to CLAUDE.md. It now holds three versions of the
  rule, worded a little differently, and one of them conflicts with an older exception.
- **With:** `/lesson` finds the existing lines, strengthens one instead of adding another,
  keeps your exact wording and reason, and shows you the conflict with the old exception
  so you can choose.
- **Gain:** one clear rule instead of three near-copies. Later sessions follow it without
  being told again.

### 6. A decision that stays decided
*`/decision` · `/checkpoint`*

You picked a name, a library or an architecture last week, after weighing the options.

- **Without:** a fresh session "helpfully" suggests the option you already rejected, and
  you argue it again.
- **With:** the session starts with "4 settled decisions for this project". The log shows
  who decided, why, and what was rejected. Reversing a decision takes a new entry from
  you, and the history stays.
- **Gain:** settled questions stay settled, and you can always see why.

### 7. A ten-agent audit with a reviewer
*`/swarm`*

Audit a large module for bugs, dead code and missing tests before a release.

- **Without:** you write a paragraph assigning models. Every agent is Opus, so the cost
  goes up, or none is, so the hard parts get skimmed. Nobody checks the findings.
- **With:** `/swarm 10 audit the billing module`: 6 Sonnet, 3 Opus and 1 Fable reviewer.
  The hard parts go to Opus. The reviewer reads the workers' output cold, after all of
  them report.
- **Gain:** the right model for each piece, and a review that isn't anchored to the
  orchestrator's view.

### 8. Sessions that feel slower and more confused
*`/context-audit` · `/lesson`*

Months of rules, memory notes and plugins. Every session starts heavier, and sometimes the
agent follows the wrong rule.

- **Without:** nobody knows what loads at start or how big it is. A file cut off on load
  drops its last rules without warning, and a "LIVE since…" claim was true two months ago.
- **With:** `/context-audit` measures what loads, proves the faults, quotes both sides of
  each contradiction with file:line, and fixes only what you approve, with a backup. The
  next audit is compared with this one.
- **Gain:** a lighter, consistent start for every session, so the fix pays off in every
  later session.

### 9. The feature that is "almost done" all week
*`/define-done` · `/is-done` · `/done`*

"Make the shop work great on mobile." By Wednesday the agent says it's nearly there, and
on Friday it still is.

- **Without:** nobody wrote down what "great on mobile" means. The code is merged but not
  deployed, the deploy was never checked on a real phone width, and the agent says "done"
  because its own part feels finished.
- **With:** `/define-done make the shop work great on mobile` turns the goal into criteria:
  Lighthouse mobile score, no horizontal scroll at 375 px, checkout tested on live, each with
  a check, an owner and how far it must go. `/is-done` shows *4 of 6 met; C5 deploy is the
  agent's move, C6 phone test is yours*. `/done` deploys, proves every criterion on live and
  closes the records.
- **Gain:** "almost done" becomes a short list with owners, and the last mile (deploy, check
  live, tidy up) stops falling off the end.

### 10. A generated file that keeps getting edited by hand
*`/brief` · brief guard*

A file is built from source data on every build, and agents keep "fixing" it directly.

- **Without:** the fix works until the next build overwrites it, then the bug comes back and
  nobody knows why.
- **With:** the brief lists the file under "Don't touch". The guard refuses the edit on the
  spot and the agent edits the source instead.
- **Gain:** a rule the agent can't forget, because a hook enforces it on every edit.

### 11. The second customer who wants the same thing
*`/distill`*

You spent a day getting an agent to build a client demo site: dead ends, a font that broke
the build, a deploy step nobody had written down. Now a second client wants one.

- **Without:** a fresh session starts from zero, repeats the same dead ends, and you
  explain the deploy step again.
- **With:** `/distill` read the first day's sessions, separated what was specific to that
  client from what is the method, and wrote a skill with its stages, scripts, checks and
  gotchas. A cold reader proved it can be followed without the history.
- **Gain:** the second job starts where the first one ended. Each run makes the skill better
  with `/distill update`.

### 12. A pricing page nobody remembers
*`/try`*

You ask for a new pricing page. Every agent delivers three cards, a toggle for monthly and
yearly, and a FAQ.

- **Without:** "be creative" in the prompt gets the same three cards with a gradient.
- **With:** `/try a pricing page people screenshot`. The try names the three-card page as the
  boring answer and is not allowed to deliver it. It studies how pricing is shown in other
  fields, picks the boldest direction it can make real, builds it in its own worktree, and
  reports what is real and what is stubbed.
- **Gain:** you see what's possible without risking anything that exists, and you can still
  ask for the safe version.

### 13. Where could this product go next?
*`/adventure`*

A product works and the roadmap is a list of polish items. You want to see directions
nobody on the team has thought of.

- **Without:** a brainstorm, or one agent asked for ideas, gives the same first ten: dark
  mode, an onboarding tour, a dashboard, an AI assistant. Ten agents give the same ten in
  different words.
- **With:** `/adventure 10 the product`: 6 Sonnet, 3 Opus, 1 Fable. The ten obvious ideas are
  written down and forbidden. Each worker gets its own territory, builds a working version
  of its swing in its own worktree, and the Fable reviewer opens all of them, strikes the
  ones that slid back to safe ground and ranks the rest.
- **Gain:** a ranked map of directions you can open and click, not a slide of bullet points,
  and nothing in the real project touched.

### 14. The hooks that stopped working
*`/doctor` · `/cure`*

After an update or a settings edit, a hook quietly stops firing. Hooks never fail loudly, so
nothing tells you.

- **Without:** you find out weeks later that no checkpoint was written since the update and
  the evidence gate never ran.
- **With:** `/doctor` names the problem (*PostCompact hook wired twice, checkpoint script not
  executable*) and the fix for each. `/cure` applies the safe ones, asks for the rest, backs up
  what it changes and runs `/doctor` again to show before → after.
- **Gain:** "is it even running?" takes one command, and the repair can't make things worse.

---

## Why operators should run these skills

**The model is good. Most of what goes wrong is in the harness.** Most failures in long
agent sessions don't come from the model writing bad code. They come from state lost at
compaction, a task that was never pinned down, claims nobody checked, and instructions
that drifted. That is the operator's job, and these skills take the repetitive parts of it
over, with files, hooks and checks instead of reminders.

- **Files, not memory.** Checkpoints, briefs and decisions live on disk, per project,
  outside the repo. A compact, a crash or a new session can't take them away.
- **Enforced, not requested.** A line in CLAUDE.md is a request the model can forget.
  Hooks run every time: around every compaction, at every session start, at every stop.
- **Measured, not guessed.** Context size comes from the token usage the API reported.
  Load sizes come from the session transcript. Drift comes from live git. Anything not
  checked is marked UNVERIFIED.
- **Your words, not the model's.** Briefs, lessons and decisions quote you. They never
  strengthen what you said, and they never record the model's preference as yours.
- **Cheap on context.** A session start adds one-line pointers: where the checkpoint is,
  how many decisions, which project. Files are read only when needed, so the skills don't
  add the bloat they exist to fight.
- **Safe by default.** Hooks always exit 0 and never block a compaction. Files are readable
  only by you. Nothing is written into your repo, except the `ROADMAP.md` you ask for. Audits and lessons change shared files
  only after your yes, with a backup.
- **Tuned on real sessions.** The evidence gate was replayed over 408 real turns before it
  shipped. Each false alarm it raised in live use became a regression test.
- **No dependencies.** bash, jq and git. It runs on macOS's stock bash 3.2 and on Linux.
  Installing twice changes nothing, and uninstall
  removes it all.

## Install

```bash
git clone https://github.com/harnessoperator/harnessoperator-skills
cd harnessoperator-skills && bash install.sh
```

The installer copies the commands to `~/.claude/commands/` and the hooks and helpers to
`~/.claude/hooks/harnessoperator/`, and wires the hooks into `settings.json`. Your other
hooks are kept. `bash uninstall.sh` reverses it. Turn the gate off for one session with
`HO_EVIDENCE_GATE=off`. Full details: [README](../README.md).
