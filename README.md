# harnessoperator-skills

<p><strong>Your coding agent forgets, guesses and says "done" too early.<br>
These skills make it remember, agree and prove.</strong></p>

**What this is:** add-ons for [Claude Code](https://docs.claude.com/en/docs/claude-code)
that fix the ways long agent sessions go wrong. They include 22 slash commands and 5 hooks
that run on their own. You install them with one script. They need only `bash` and `jq`.
Nothing leaves your machine, except when you ask `/upkeep` to check your project online.

**Who it's for:** anyone who runs AI coding agents for hours a day, across many projects:
"harness operators".

**What changes:** work survives compaction and new sessions. The agent confirms the task
before it builds. It can't say "tests pass" or "deployed" without a check. The setup
tells you when something in it is broken, and a project that shipped stays true, safe and tidy.

---

## The skills, in four groups

### 1. Remember: nothing is lost between sessions

When the context fills up, Claude Code replaces the conversation with a summary, and the
exact stopping point, the unpushed branch and the failed approach go with it. These skills
keep the state on disk instead.

| Skill | What it does | How it runs |
|---|---|---|
| **compact** | Turns every compaction into a resumable checkpoint file and keeps the raw transcript. It warns when the summary skipped something. | Automatic |
| **`/checkpoint`** | Writes a verified record: done, in progress, not started, decisions, gotchas, and where to resume. | You type it |
| **`/summary`** | Answers "where are we?" from the checkpoint, checked against live git. `/summary all` covers every project. | You type it |
| **`/compact-check`** | Answers in three lines: should I compact, and is it safe right now? | You type it |
| **`/decision`** | Logs a settled choice once, with the reason. Every new session is told it's in force. | You type it |
| **`/lesson`** | Turns a correction into one rule, filed once. `/lesson mine` finds the corrections you never filed. | You type it |
| **`/distill`** | Turns finished work into a skill that does it again from a different starting point: the path that worked, its scripts, checks and dead ends. | You type it |

### 2. Prove: the agent builds what you asked and shows it works

| Skill | What it does | How it runs |
|---|---|---|
| **`/idea <idea>`** | Starts new work from an idea in your own words: researches it deeply (code, docs, primary sources), writes a plan and proposes what done means, then stops for you to approve or change both. On approval it saves them as the brief and the definition of done. | You type it |
| **`/brief`** | Before any code, writes the task back as a short brief you confirm: your words, your focus, checkable "done means", scope, what not to touch. | You type it |
| **`/plan`** | Turns the agreed brief and definition of done into a plan any agent can carry out cold. It reads the real code and measures a baseline first, puts the riskiest unknown first, and gives every step exact files, needs, a check that can fail, edge cases, a way back, a complexity and the cheapest model that can do it (Sonnet, Opus or Fable). A script checks the plan, a cold-reading agent and a hostile reviewer attack it, then it stops for your approval. | You type it |
| **`/prepare`** | Collects the needs of every step of the approved plan into one checked list (yours, mine, waiting on others), waits for your changes, and on `go` or `start` prepares what is the agent's and runs the plan one step at a time through the dispatcher, each step on its own model. | You type it |
| **`/define-done`** | Any time, in one sentence: turns your goal into checkable criteria, each with an owner (agent or you) and how far it must go (built, live, proven on live). Asks at most three questions, each with a default. | You type it |
| **`/is-done`** | Runs every check of that definition now and shows what is met, what is left, and whose move it is. Changes nothing but the definition's evidence. | You type it |
| **`/done`** | Does the agent's part of what is left, proves every criterion again, closes the records, and says "done" only if it is. `/done force: <reason>` closes with the gaps on record. | You type it |
| **brief guard** | Blocks edits to anything the brief lists under "Don't touch". | Automatic |
| **evidence gate** | When the agent claims "tests pass", "deployed", "merged" or "fixed", it checks that this turn actually ran something that shows it. If not, it sends the agent back once. It also holds "done" to the checks in the brief and in this session's definition of done. | Automatic |

### 3. Run: operate the harness at scale and keep it healthy

| Skill | What it does | How it runs |
|---|---|---|
| **`/swarm N`** | Splits a task across N subagents with a fixed model mix and a reviewer who checks their output. Given an approved `/plan`, it runs the plan with any N: each step on the model the plan chose, never before its dependencies, never two steps writing the same file, never a one-way step without your approval; a failed step or a refuted spike stops the run instead of leaving it waiting. | You type it |
| **`/adventure N`** | A swarm of `/try` agents: the `/swarm` model mix, but every worker is sent into a different unexplored territory to take the big swing there, each in its own worktree, with Fable judging which swings are real. | You type it |
| **`/try <idea>`** | The big swing: skips the sensible answer, goes to the bottom of the subject and builds the version that makes people stop and look. Always a subagent on the best model at the highest effort, in its own worktree, with an honest "real or not" report. | You type it |
| **`/context-audit`** | Measures everything loaded before your first message and finds contradictions, duplicates and stale rules. It fixes them only with your OK. | You type it |
| **`/router`** | Agentic Knowledge Router: gets the agent to the right few items in a knowledge source too big to read (skills, effects, policies, past projects). Each item is described once on a card (what it is, when to use it, when it only looks right); a short list of situations says which cards serve which need. `/router build <source>` makes one and refuses weak cards. | You type it |
| **`/doctor`** | Checks that every hook, setting and command is installed, wired and working, and names the fix for each problem. | You type it |
| **`/cure`** | Applies `/doctor`'s fixes. Safe ones run on their own; the rest need your OK. Then it checks again. | You type it |
| **project picking** | In a folder holding many repos, a new session settles which project it's in before its first edit. | Automatic |

### 4. Keep: the project stays good after it ships

| Skill | What it does | How it runs |
|---|---|---|
| **`/upkeep`** | Measures what decayed since last time: work that exists on one machine only, dependencies with known holes, runtimes losing support, docs that name files long gone, a website or GitHub page that says something no longer true, a domain or certificate running out, releases nobody was told about, leftovers. `/upkeep fix` repairs it in small batches and archives instead of deleting. | You type it |
| **`/roadmap`** | Keeps one short, honest `ROADMAP.md`: Now (three at most), Next, Later, Not doing. Problems, not features; every item with its evidence; what nobody would argue for today is let go. | You type it |
| **upkeep reminder** | Says in one line at session start that a project's check is overdue. Only for projects you set up. | Automatic |

**New here?** [docs/GUIDE.md](docs/GUIDE.md) explains every skill in depth and makes the
case for running them.

## How to use them: one working day

```
morning     /summary all              what's open in every project, and the next step
new idea    /idea instalment payments research, plan and done, approved before any build
start task  /brief UI matters most    agree on the task; nothing is built until you say go
work        (automatic)               gate checks claims · guard protects files · compaction saved
milestone   /checkpoint               a verified "last known good"
you correct /lesson                   the correction becomes a rule, filed once
mid-task    /define-done works on phones  what "done" means here, as checks with owners
            /is-done                  what is still left, measured now
            /done                     finish the agent's part, prove it, close the records
you decide  /decision                 settled, and every later session knows it
it worked   /distill ~/code/shop-site the hard-won way of doing it becomes a skill for the next one
big job     /swarm 6 audit billing    six agents, the right models, one reviewer
be bold     /try a pricing page people screenshot   the version nobody asked for, in its own worktree
explore     /adventure 10 the onboarding   ten bold directions at once, ranked by a reviewer
weekly      /doctor  →  /cure         is everything still working? fix what isn't
monthly     /upkeep  →  /upkeep fix   what went stale, unsafe or untrue since last time
            /roadmap                  what comes next, and what to let go
```

## Use cases

| Situation | Without | With |
|---|---|---|
| A long refactor compacts twice | The summary forgets the unpushed branch and the failed approach. | `/summary` resumes from a verified checkpoint, checked against git. |
| Monday morning, twelve projects | You open each one to remember where it stood. | `/summary all` gives one table: what's open, what's next. |
| "All tests pass" | Said from memory; nobody ran them. | The gate sends the agent back to run them and quote the result. |
| A UI-first feature | The agent polishes the backend and rushes the screen. | `/brief UI is the most important part` sets the priority before any code. |
| A generated file | Edited by hand, then overwritten on the next build. | Listed under "Don't touch", so the guard blocks the edit. |
| The same correction, again | You type it every week. | `/lesson` files it once; `/lesson mine` finds the ones you forgot. |
| The same kind of job, for the next customer | The agent starts from zero and repeats the tries that failed last time. | `/distill` turned the first job into a skill: its stages, scripts, checks and dead ends. |
| A choice made last week | Comes back as a fresh question. | `/decision` logs it; new sessions are told it's settled. |
| The hooks stopped firing | Silent. You notice weeks later. | `/doctor` names the problem; `/cure` fixes it and checks again. |
| "Almost done" all week | Merged but not deployed, deployed but never checked live. | `/define-done` lists the checks with owners; `/is-done` measures the gap; `/done` closes it. |
| You want the remarkable version | "Be creative" gets the safe version with a gradient. | `/try` refuses the obvious answer and builds the bold one in its own worktree. |
| A project that shipped in spring | The site quotes old numbers, a dependency has a hole, the domain runs out in three weeks. A customer tells you. | `/upkeep` lists it, worst first; `/upkeep fix` repairs it; the next session reminds you when the check is due. |
| Where could the product go next? | Ten agents give the same ten ideas in different words. | `/adventure 10` forbids the obvious ten, sends each agent somewhere else, and a reviewer ranks what they built. |

Fourteen worked examples, each with what happens with and without the skills, are in [docs/GUIDE.md](docs/GUIDE.md#fourteen-use-cases-where-they-make-the-biggest-difference).

---

## Quick start

```bash
git clone https://github.com/harnessoperator/harnessoperator-skills.git
cd harnessoperator-skills
./install.sh
```

Then **start a new Claude Code session**, since hooks load at session start.

**Requirements:** `bash`, `jq` (`brew install jq` or `apt install jq`), and a Claude
Code version with `PreCompact`, `PostCompact`, `SessionStart`, `Stop` and `PreToolUse` hooks. `git` is
optional; it is used to find the repo root and to check branch state. macOS and Linux
are supported. CI runs the test suite on Ubuntu; on macOS it is started by hand.

`install.sh` is safe to run again, for example to update after a `git pull`. It
merges into your existing settings instead of replacing them, never duplicates its
own entries, and backs up every file it changes first
(`<file>.bak-harnessoperator-<timestamp>`). Here is exactly what it does:

| Installs | To |
|---|---|
| `commands/checkpoint.md`, `commands/summary.md`, `commands/swarm.md`, `commands/context-audit.md`, `commands/compact-check.md`, `commands/lesson.md`, `commands/distill.md`, `commands/try.md`, `commands/adventure.md`, `commands/decision.md`, `commands/idea.md`, `commands/plan.md`, `commands/prepare.md`, `commands/brief.md`, `commands/doctor.md`, `commands/cure.md`, `commands/define-done.md`, `commands/is-done.md`, `commands/done.md`, `commands/router.md`, `commands/upkeep.md`, `commands/roadmap.md` | `~/.claude/commands/` |
| `hooks/checkpoint.sh` | `~/.claude/hooks/harnessoperator/checkpoint.sh` |
| `hooks/evidence-gate.sh` | `~/.claude/hooks/harnessoperator/evidence-gate.sh` |
| `hooks/brief-guard.sh` | `~/.claude/hooks/harnessoperator/brief-guard.sh` |
| `hooks/context-watch.sh` | `~/.claude/hooks/harnessoperator/context-watch.sh` |
| `hooks/checkpoint-guard.sh` | `~/.claude/hooks/harnessoperator/checkpoint-guard.sh` (PreToolUse: decision IDs only via `decision-log.sh add`; a `CHECKPOINT.md` must carry this session's id) |
| `scripts/context-inventory.sh` | `~/.claude/hooks/harnessoperator/context-inventory.sh` (run by `/context-audit`, not a hook) |
| `scripts/compact-check.sh` | `~/.claude/hooks/harnessoperator/compact-check.sh` (run by `/compact-check`, not a hook) |
| `scripts/lesson-search.sh` | `~/.claude/hooks/harnessoperator/lesson-search.sh` (run by `/lesson`, not a hook) |
| `scripts/lesson-mine.sh` | `~/.claude/hooks/harnessoperator/lesson-mine.sh` (run by `/lesson mine`, not a hook) |
| `scripts/distill-gather.sh`, `scripts/distill-check.sh` | `~/.claude/hooks/harnessoperator/` (run by `/distill`, not hooks) |
| `scripts/decision-log.sh`, `scripts/checkpoint-dir.sh` | `~/.claude/hooks/harnessoperator/` (run by `/decision`, `/checkpoint`, `/summary` and `/brief`, not hooks) |
| `scripts/lock.sh` | `~/.claude/hooks/harnessoperator/lock.sh` (the lock `decision-log.sh` and `plan-run.sh` share, not a hook) |
| `scripts/done-contract.sh` | `~/.claude/hooks/harnessoperator/done-contract.sh` (run by `/define-done`, `/is-done` and `/done`, not a hook) |
| `scripts/router.sh` | `~/.claude/hooks/harnessoperator/router.sh` (run by `/router`, not a hook). Routers you build live in `~/.claude/routers/`, which the installer never touches |
| `scripts/upkeep.sh`, `scripts/roadmap.sh` | `~/.claude/hooks/harnessoperator/` (run by `/upkeep` and `/roadmap`, not hooks). Profiles, reports and archives live in `~/.claude/upkeep/`, which the installer never touches |
| `scripts/doctor.sh`, `scripts/cure.sh` | `~/.claude/hooks/harnessoperator/` (run by `/doctor` and `/cure`, not hooks), plus a `source` file naming the checkout it was installed from |
| Hook entries: `PreCompact`, `PostCompact`, `SessionStart` (matcher `compact\|startup`), `Stop` (evidence gate, context watch), `PreToolUse` (brief guard, matcher `Edit\|Write\|MultiEdit\|NotebookEdit\|…ctx_patch`; checkpoint guard, matcher `Edit\|Write\|MultiEdit\|Bash\|…ctx_patch\|…ctx_shell\|…__shell`) | merged into `~/.claude/settings.json` |
| `compact/compact-instructions.md` | appended to `~/.claude/CLAUDE.md` between `harnessoperator` marker comments |

If your `CLAUDE.md` already has a `## Compact instructions` section that you wrote
yourself, the installer leaves it alone and tells you to merge by hand.

---

## Each skill in detail

### The daily loop

```
 work ──► /checkpoint at a milestone ──► keep working ──► context fills up
                                                              │
                                    compaction (automatic) ◄──┘
                                    • summary saved as a checkpoint
                                    • raw transcript kept
                                    • fresh context told where both are
                                                              │
 /summary ◄── "where are we?" ◄── keep working ◄──────────────┘

 next morning, new session ──► told "last checkpoint: … (14h old)" ──► /summary
 many projects? ──► /summary all
```

### When to use each one

**compact (automatic):** you don't call it. It runs on every manual `/compact` and
every auto-compact. You'll notice it in three places:

- After a compact, the session is told where its checkpoint and full transcript are,
  so it re-checks instead of guessing.
- If the summary skipped a required section, the hook fills it from the summary's own
  sections (Pending Tasks, Optional Next Step) and from live git, and marks the file
  `FILLED`. Only a section it can't fill marks the file `INCOMPLETE`, with a warning.
- Opening a new session in a project that has a checkpoint adds one cheap line to the
  context: `Last work checkpoint for this project: … (2d old)`. The file itself isn't
  loaded.

**`/checkpoint`:** run it when the state is worth freezing:

| Moment | Why |
|---|---|
| Before a manual `/compact` | The model still holds the full context, so this is the best checkpoint you'll get. |
| At the end of the day, or before switching projects | Tomorrow's session starts from verified facts, not from memory. |
| After a milestone: tests green, PR opened, deploy done | Records exactly what is true, with SHAs, branches and URLs. |
| Before something risky: a big refactor, a migration, a rebase | A clear "last known good" to come back to. |
| Before handing work to another person or agent | Gives a self-contained briefing. |

It verifies before it writes: it runs `git status`, lists branches with no remote, and
checks deploy state, and it marks anything it couldn't check `UNVERIFIED`. It carries
forward every item from the previous checkpoint that is still true, and adds a line
to `## History`. Add a focus to put one area first: `/checkpoint only the billing work`.

**`/summary`:** run it whenever you'd otherwise ask "what's the status?"

| Moment | Why |
|---|---|
| Coming back to a session after a break, or right after a compact | Rebuilds the picture: done, in progress, not started, and what to run next. |
| Starting a new session on old work | Reads the checkpoint, then checks it against live git state. |
| Before a stand-up or status update | A ready-made list with exact SHAs, PRs and versions. |
| `/summary all`, first thing in the morning | One table across every project: what's open and the next step for each. |

If no checkpoint exists, `/summary` writes one first. If the code has moved on since
the checkpoint (new commits, a branch pushed, a deploy changed), it reports the
**drift** and offers `/checkpoint`. It never rewrites the file without asking.

### `/swarm`: one line instead of a staffing paragraph

Instead of typing *"start 4 Sonnet subagents for lighter tasks, 2 Opus for heavier
ones, and a Fable to check their work"* every time, type `/swarm 6` or
`/swarm 10 audit the billing module`.

| N | Sonnet | Opus | Fable |
|---|---|---|---|
| 6 | 4 | 2 | 0 |
| 7 | 4 | 2 | 1 |
| 10 | 6 | 3 | 1 |
| 20 | 12 | 6 | 2 |

The rule: from N = 7 there is one Fable reviewer per 10 agents, rounded up. The rest
split ⅔ Sonnet and ⅓ Opus. The full table is in [`commands/swarm.md`](commands/swarm.md),
and a test keeps it in step with the formula.

- Opus gets design, tricky logic, security and root-cause work. Sonnet gets sweeps,
  mechanical edits, tests and docs.
- Workers launch in parallel, and agents whose work would edit the same files are
  merged or isolated in worktrees.
- The reviewers start only after every worker has reported. They get the workers'
  reports and changed paths, never the orchestrator's conclusions.
- If the task has fewer real pieces than N, it uses fewer agents and says why. It
  never invents busywork.

### `/try`: the big swing

Every other skill here makes the agent more careful. `/try` is the one that tells it not
to be. An agent's defaults are the smallest change, the familiar pattern and the answer
nobody can criticize, which is right for most work and useless when you want to see what
is possible.

```
/try an onboarding that teaches the product by playing it
```

- **Refuses the boring answer.** It writes down what a competent agent would deliver, and
  is not allowed to deliver that.
- **Goes to the bottom of the subject first,** until it can say one thing that would
  surprise someone who works in the field. The try usually starts there.
- **Finds the swing.** At least seven directions (ten times more, the assumption nobody
  checks, upside down, stolen from another field, alive, all of it, the one it would build
  unreviewed), then the one with the biggest reaction that can be made real. It names
  **the moment**: what a person sees in thirty seconds that makes them say "wait, what?".
- **Always a subagent, always a worktree.** Your session only launches it. The try runs
  in a subagent on the strongest model at the highest effort, in a git worktree of its
  own, so nothing that exists is touched and nothing is merged.
- **Builds it for real,** moment first. Your session then opens the result itself before
  it passes the report on.
- **Breaks style rules, keeps safety rules.** Smallest diff, house patterns, literal scope
  and "no new dependency" are suspended. Your data, secrets, and anything that publishes,
  sends, deploys, merges, spends or deletes are not.
- **Reports honestly:** the moment, what is real and what is stubbed, each rule it broke on
  purpose, the boring answer it refused, and the one command that throws it all away.

### `/adventure`: a swarm of tries

`/try` sends one agent in one bold direction. `/adventure` sends N of them in N different
directions at once, so you see the ground, not one spot on it.

```
/adventure 10 the onboarding flow
```

- **Same mix as `/swarm`.** ⅔ Sonnet and ⅓ Opus, and from N = 7 one Fable reviewer per
  10 agents. Every worker runs at the highest effort in a worktree of its own.
- **Burns the obvious first.** Before launching, the session writes the boring answer and
  the ten improvements anyone would list. That is the forbidden list: no worker may
  deliver one of them.
- **One territory per worker,** as far from the forbidden list and from each other as it
  can get: ten times more, the unchecked assumption, upside down, stolen from another
  field, a different user or medium. Opus takes the territories most likely to hit a wall.
- **Every worker is a `/try`.** Its brief is the try section of `commands/try.md`, read
  fresh each run, plus its territory and the forbidden list.
- **Fable judges.** It opens each moment itself, strikes safe ideas in costume, checks
  every "real or not" claim and ranks the rest by daring × realness.
- Nothing is merged, deployed or published. You get a ranking and one cleanup command.

### `/context-audit`: what every session reads before you type

Everything that loads at session start costs tokens every time. That covers `CLAUDE.md`
files, the memory index, hook output, the skill list, MCP instructions and the output
style. A contradiction in any of them leaves the model guessing which rule you meant.

- **Measured, not guessed.** `context-inventory.sh` reads the newest session
  transcript, which records exactly what Claude Code loaded and how big each part was.
  It prints a table, largest first, plus the faults a script can prove:
  - a file that was cut off when it loaded
  - memory index links to missing files, and memory files that are not in the index or one link away from it
  - paths that no longer exist
  - leftover HTML
  - "LIVE" or "deployed" claims with an old date
- **Judged by the model.** It looks for contradictions (both sides quoted, with
  `file:line`), duplicates, rules in the wrong file, vague rules, and state that belongs
  in memory rather than in an index line. It verifies every stale-looking claim with a
  real check before calling it stale.
- **Tracked.** Each report is saved to `~/.claude/context-audits/<project>/` and
  compared with the previous one.
- **Changes nothing on its own.** Fixes are applied only after you approve them, with a
  backup, and never to installer-managed blocks or generated files.

### `/compact-check`: compact now, or not yet?

Two questions, one short answer: is the context big enough that compacting helps, and
would compacting right now lose anything?

```
COMPACT: soon — context ≈142k of 200k (71%), window assumed.
SAFE NOW: no — 2 background agents still running; api has 3 uncommitted files and no checkpoint.
DO FIRST: wait for the agents, /checkpoint, then /compact.
```

- **Measured, not guessed.** `compact-check.sh` reads the token usage the API reported
  for the last model turn (input + cache read + cache creation). Under 50% of the window
  is `no`, 50–74% is `soon`, 75% or more is `yes`.
- **The window is detected where it can be.** `HO_CONTEXT_WINDOW` wins, then a `[1m]`
  model id, then a context already past 200k (which proves a larger window). Otherwise it
  assumes 200k and the answer says `window assumed`.
- **Safety has two halves.** The script lists every repo the session touched with its
  uncommitted and unpushed counts, and the age of the project's checkpoints. The model
  adds what no file records: agents or shells still running, a half-done edit, a question
  you haven't answered.
- **What a compact already saves.** The hook keeps the raw transcript and the summary, so
  nothing is unrecoverable. `/compact-check` still sends you to `/checkpoint` first when
  state lives only in the context, because that is the verified record.
- **Read-only.** It never compacts, commits or edits anything.

### `/lesson`: a correction, written down once

When you correct the model ("never merge without asking", "comments explain why"),
type `/lesson`, or `/lesson <the correction>`, and it becomes a rule that future
sessions follow:

- **Stated in your words.** The rule as one behaviour, its **Why** (your reason or the
  incident), and **How to apply**. It never strengthens what you said: "prefer" stays a
  preference, and "in this repo" doesn't become "everywhere".
- **Filed in one home.**
  - State that will change goes to memory.
  - A project-only convention goes to that project's `CLAUDE.md` (shared) or memory
    (personal).
  - How you work everywhere goes to the global `~/.claude/CLAUDE.md`.
  - If a hook or a permission could enforce it, it says so too.
- **Checked against what's already there.** `lesson-search.sh` lists the homes and every
  existing line on the topic: the global file and its `@imports`, every `CLAUDE.md` from
  here up, rules folders, and the memory index, descriptions and feedback notes. If the
  rule already exists, it's strengthened instead of duplicated. If it conflicts with an
  existing rule, you choose which one wins, and the loser is changed too.
- **Asks only when it should.** Memory and the global file are written straight away,
  with a backup. A project `CLAUDE.md` that others share, or a rule that reverses an
  existing one, waits for your yes.
- **Mines the corrections you never filed.** `/lesson mine [days] [all]` reads past
  session transcripts (this project's, last 30 days by default) and lists the typed
  messages that read like corrections ("No, I told you…", "why did you…", "never…"),
  each with the end of the reply it answered. Answers to questions, bare orders like
  "stop", hook notes, agent messages and pasted text are left out. The model groups the
  repeats, drops anything an existing rule already covers, and shows a numbered list.
  It files only the ones you pick.

### `/distill`: do it again, without the tries that failed

Some sessions end with more than a result. After the plans, the dead ends and your
corrections, you have a way of doing the job that works. The next job of the same kind,
for another customer or another product, should start from that, not from zero.

```
/distill ~/code/shop-site as shop-launch
```

- **Gathers what a model can't read whole.** `distill-gather.sh` finds every session that
  worked in the folder (also the ones started in a parent folder), with their checkpoints,
  decision logs and memory notes. It boils transcripts of tens of megabytes down to an
  evidence pack: what you typed, each command and how often it ran, each file and how often
  it was rewritten, the tools used, and every call that failed. Secret-shaped values are
  blanked before anything is written.
- **Rebuilds the path that worked,** in the order it would be done next time, with the
  dead ends, your corrections as the quality bar, and every point where you had to decide.
- **Sorts every concrete value into four kinds:** a constant goes into the skill, an input
  becomes a named input, a choice becomes a question with this run's answer as the default,
  and an accident is dropped. You confirm the list before anything is built.
- **Writes a whole package,** in `~/.claude/skills/<name>/`: a short `SKILL.md`, an intake
  form, a file per stage, the gotchas, the scripts that worked (generalized, with a
  preflight), templates, and a `PROVENANCE.md` that says what it rests on.
- **Proves it.** `distill-check.sh` fails the package if it names a file that isn't there,
  carries a secret, or still contains the first run's values outside the examples. Then a
  fresh subagent, given only the skill and a different starting point, plans the run and
  lists every place it had to guess. Those gaps are fixed.
- **Keeps your approvals yours.** Publishing, sending, deploying and spending were approved
  for the first run only; the skill asks again every time.
- **Learns.** `/distill update <name>` after each run folds the new experience back in.

### `/router`: the right knowledge, without reading all of it

Some knowledge is too big for an agent to read before choosing: hundreds of installed skills, 226
psychological effects, every policy, every past project. Search over chunks returns text
that looks like the question; it cannot say when an item is the right one, when it only
looks right, or what to use instead. An Agentic Knowledge Router can, because every item
was described once, for exactly that purpose.

```
/router build ~/notes/effects as psychology
/router fewer people should cancel our subscription, without being sleazy
```

- **One router per knowledge type.** A router is a folder: `router.json` (what the source
  holds, when to consult it), `cards.jsonl`, `routes.jsonl`, `evals.jsonl`.
- **One card per item.** `what` it is, `use_when`, `not_when` with the card to use
  `instead`, the `asks` people really type, a `caveat`, and how to `open` the whole item.
- **Situations bridge the two languages.** People ask in situations ("fewer
  cancellations") and items answer in subjects ("peak-end rule"). Each situation lists
  the cards that serve it, best first, and the cards never to use there. There are few
  enough for the agent to read them all and pick by meaning.
- **The agent chooses, the script narrows.** `router.sh find` returns five cards in about
  a fifth of a second, with no model and no network; the agent picks by `use when` and
  `not when`, opens only what it picked, and says so when nothing fits.
- **Describing is done once, so it is checked hard.** `router.sh check` refuses a card
  with a vague or missing line, an ask that sits on two cards, and an ask that does not
  find its own card once that ask is taken out of it, through the same path `find` uses.
  `router.sh eval` runs the real needs you wrote before the cards. A blind agent and a
  describer test finish the proof.
- **The honest number is kept apart.** Evals get fixed against until they pass, so their
  pass rate says little about a new need. `router.sh eval <name> --holdout` runs needs
  nobody fixes the router against, reports the number and never fails.
- **A guess is treated as a guess.** A situation the agent chose outranks the words of
  the need and removes its `never` cards. One the script guessed from a word counts for
  less than a full word match and only warns on its `never` cards. The closest card by
  words always keeps a place in the shortlist, and `find` says when even that card covers
  little of the need.

Measured on a 226-item source, on needs it was never fixed against: 12 needs written by
a reviewer found the right item for 9 when the script guessed the situation and for 11
when the situation was chosen (5 and 8 before the scoring in this version).

### `/decision`: settled once, not argued again

A checkpoint is replaced every time, and a compact summary is a narrative, so a choice
made three sessions ago tends to come back up as a fresh question. `/decision` keeps
them in `~/.claude/checkpoints/<project>/DECISIONS.md`:

```
## D3 — 2026-11-24 — Name the command /compact-check
- **Decided by:** user
- **Why:** /docompact reads like an order to compact; the command only advises
- **Rejected:** /docompact, /shouldcompact
- **Applies to:** harnessoperator-skills
- **Status:** active
```

- `/decision <the choice>` records one. With no text, `/decision` lists the ones in
  force.
- **Append-only.** Reversing a decision adds a new entry that supersedes the old one,
  whose Status line is the only thing that changes. It's recorded only if the user
  made the reversal.
- **Honest authorship.** "Decided by" says whether it was the user, the model with the
  user's approval, or the model alone.
- **Seen at every start.** A new session, and a session right after a compact, are told
  "N settled decisions for this project: <path>". `/summary` lists them, and
  `/checkpoint` adds its own "Decisions made" items to the log.

### `/define-done`, `/is-done`, `/done`: what done means, how far off it is, and closing it

A session that is "almost done" is the most expensive kind: the last steps (merge, deploy,
check it on the live site, tidy up) are the ones that get forgotten. These three keep one
definition of done per session, on disk, and measure against it.

```
/define-done make this project work great on mobile   write the definition
/define-done also the admin pages                     add criteria to it
/is-done                                              measure it now
/done                                                 close it, or say exactly what is yours
/done waive C3: not this week                         drop one criterion, on record
/done force: shipping as is                           close with every gap on record
```

- **Checkable, with owners.** "Great on mobile" becomes things an outsider can see: no
  sideways scroll at 360 px, tap targets at least 44 px, a Lighthouse score. Each criterion
  names its check (a command in backticks, a URL, a viewport, a PR), an owner (`agent`,
  `user` or `external`) and a step on the ladder
  `agreed → built → checked → integrated → live → proven → closed`. Deployable work aims
  at `closed`: live, checked on live, and nothing left dangling.
- **It proposes, then carries on.** At most three questions, each with a default. With
  none, the definition is shown and the work goes on; you correct it by replying.
- **`/is-done` measures and stops.** Every check runs again now; an old tick at another
  commit counts as unknown. The report lists the agent's next steps and your moves, then
  waits for `go` or `/done`.
- **`/done` never says done with a gap.** It does the agent's part, never yours: merging
  and approving stay with you unless the project's rules say otherwise, and it deploys
  only when the definition gives the deploy to the agent (the default when the project
  has its own deploy command; one reply moves it to you). It checks
  everything again, then runs `/checkpoint`. A criterion that fails twice the same way is
  marked blocked, not retried forever. Waivers and forced closes keep your reason, word for
  word, and are reported as "closed", not "done".
- **Enforced and remembered.** The file is
  `~/.claude/checkpoints/<project>/done/<session-id>.md`, one per session, so parallel
  sessions never overwrite each other. The evidence gate holds "done" to its commands, a
  compacted session is pointed back at it with its open count, and a new session in the
  same folder is told an earlier one left a definition open (it picks it up only when you
  say so).
- **`/brief` or `/define-done`?** `/define-done` is the result and how it is judged: "a cake
  that 7 of 10 judges call sweet and delicious". `/brief` is the whole recipe: what, when and
  how, with scope and "don't touch", waiting for "Go" before any work. Use `/define-done`
  any time, in one sentence; a session may start without one and get it later.

### `/brief`: agree on the task before the work

Most wasted work starts as a misread request, or a right request with the wrong
priorities. `/brief` reads just enough of the code to name real files and checks, then
writes the task back as a brief for you to confirm or correct before anything is built:

```
/brief                                  brief the request you just made
/brief UI is the most important part    the same, with your focus
/brief add CSV export; speed over polish  task and focus in one line
```

- **Your words, quoted.** The task and the focus are kept verbatim, and the brief never
  turns the model's preference into your requirement.
- **A focus changes priority, not scope.** It says where effort goes first and what is
  checked hardest. The rest is still done to the normal standard.
- **"Done means" is checkable:** a command, a URL, a test, a screenshot. It's what the
  task is checked against before it's called done. **Enforced:** when a turn that changed
  code calls the task done, the evidence gate checks that every command written in backticks
  under "Done means" ran after the last edit.
- **Out of scope, don't touch, assumptions** are written down, so nothing is silently
  added and every guess is yours to veto. **Don't touch is enforced:** the brief guard (a
  `PreToolUse` hook) refuses edits to any path or glob written in backticks there, such as
  `data/*.generated.js` or `config/`. Prose items stay advisory. Both checks bind only a
  session that has seen the brief, so an old one never blocks unrelated work.
- **It waits for "Go".** Running `/brief <focus>` again updates the current brief.
- **It survives compaction.** It's saved as `~/.claude/checkpoints/<project>/BRIEF.md`
  (earlier ones are archived). A compacted session is pointed back at it, and
  `/checkpoint` takes its Goal from it.

### `/upkeep`: the project, months after it shipped

A finished project decays without anyone touching it, and nothing announces it. `/upkeep`
goes and looks.

```
/upkeep                 measure; changes nothing
/upkeep fix             the small things now, in batches, with your yes where it matters
/upkeep all ~/code      every project in one table, the ones at risk first
/upkeep retire          end a project properly
```

- **Facts have one source.** A project says the same thing in many places: how many commands
  it has, what it costs, which versions it supports. In the project's profile each fact
  names its source (a command, or a value you set) and every place that repeats it: a file, a
  web page, the GitHub description. A check compares them all. The first run on this project
  found 20 commands in the repo, 17 on the website and 10 on GitHub.
- **At risk comes first.** Commits that are on no remote, packages with advisories, a runtime
  out of support, a certificate or a domain running out. A tidy folder comes last.
- **Precise, or silent.** A path in the docs is reported only if the repo once had that file
  and lost it. A squash-merged branch is recognised by its pull request, so its commits do not
  count as unsaved. A branch or worktree is offered only when it is merged and has been quiet
  for three days, and a worktree only when it holds no ignored file, such as a `.env`, that
  exists nowhere else.
- **Not checked is said.** `SKIP` names every check that did not run, or got no answer, and
  why. A check that silently did nothing looks the same as a pass.
- **Archived, not deleted.** Branches move to `refs/archive/`, which keeps every commit; files
  move to `~/.claude/upkeep/<project>/archive/`. Each step prints its undo.
- **Care fits the project.** `active`, `stable`, `paused` or `archived` decides what is
  checked and how often. Saying that an old project is over takes it off the list.
- **What a script cannot read, it dates.** Social profiles and store listings are stamped when
  somebody last looked, and with the last release announced there. Posts are drafted for you,
  never sent.
- **It stays small.** Anything bigger than an hour goes on the roadmap.

It knows npm and Composer packages. For other ecosystems it says so with a `SKIP` line. Pages
drawn by JavaScript and sitemaps of sitemaps are not read.

### `/roadmap`: what comes next, and what does not

```
/roadmap                review it: move, merge, add, let go
/roadmap add imports over 50 MB fail
/roadmap start R5       into Now, with a checkable "done when", then /brief
/roadmap ship R5        only when that check holds; changelog and announcements follow
/roadmap drop R3: nobody asked since spring
```

- **Problems, not features,** each with its evidence. "Imports over 50 MB fail" leaves the
  answer open; "rewrite the importer" has already decided.
- **Limits a script checks.** Three items in Now. Sixty days there means split it, move it
  back or drop it. After 180 days in Later, an item is argued for again or let go.
- **Not doing** keeps the refusals with their reasons, so nobody argues them again next month.
- **Built from what is there:** unfinished work in checkpoints, open issues, `/upkeep`
  findings, what you said. You decide the order; it brings the evidence.
- An existing roadmap in another shape is left as it is until you agree to convert it.

### The evidence gate: claims need a check from this turn

A rule in `CLAUDE.md` that says "verify before you claim" is only a request. This
`Stop` hook enforces it. When the model is about to end its turn, the hook reads the
final reply and the turn's tool calls from the transcript:

| The reply claims | It counts as evidence when this turn ran |
|---|---|
| tests pass, CI is green, `N passed` | a test command, `gh pr checks` or `gh run` |
| deployed, is live, in production | `curl`/`wget`/`ssh`/a deploy or health check, or a browser look. When the reply is about installing a local tool, an install script or a `cmp`/`diff` against the installed copy also counts |
| pushed, merged (next to a PR, branch or `#123`) | `git push`/`git log`/`git merge`, or `gh pr`/`gh api` |
| fixed, works now, verified | any command or browser check |
| builds, compiles | a build, compile or syntax-check command |

- **After the last code edit.** A check that ran before the code changed proved the
  old code. Writing notes, docs or memory (`*.md`, `*.txt`, `~/.claude/`) afterwards
  doesn't count as a change.
- **Claims, not mentions.** Code, quoted words, and sentences that negate or hedge
  ("not deployed", "UNVERIFIED", "once CI is green", "Nothing is merged") claim
  nothing.
- **Relays are left alone.** A turn that delegated to subagents, or one opened by an
  agent's report, passes on checks that ran in another transcript. Reviewing agents is
  a separate step.
- **One nudge, never a loop.** When a claim lacks evidence, the model is sent back once
  with the claim and what would prove it. It can run the check, mark the claim
  UNVERIFIED, or say which earlier turn proved it. The second stop always goes through
  (`stop_hook_active`). A turn that answers the gate's own feedback is never nudged
  again.
- **Calibrated on real sessions.** Replayed over 408 real turns, it blocks 4. All four
  are claims made from memory or from docs. Each false alarm found along the way,
  including the first one it raised in a live session ("now live" for skills that had
  just been installed), is now a regression test.

Turn it off for one session with `HO_EVIDENCE_GATE=off`.

### What a checkpoint looks like

```markdown
# Checkpoint — api — 2026-03-02 18:40

## Goal
"Add rate limiting to the public API", plus a later ask: per-key limits.

## Done (verified)
1. Token-bucket middleware — src/http/ratelimit.ts, branch feat/ratelimit @ 3f2c9e1,
   pushed. Verified: npm test, 41/41 passing.

## In progress
1. Per-key limits — the schema migration is written but not applied.
   Next: `npm run migrate`. Blocker: none.

## Not started
1. Dashboard for rate-limit hits.

## Decisions made
- In-process bucket instead of Redis, for now (user): a single instance until Q3.

## Gotchas found
- `npm test -- --watch` hangs in CI. Never use it in scripts.

## State of the world
- api: feat/ratelimit, clean, pushed; PR #212 open, CI green.

## Resume here
1. `npm run migrate` 2. `npm test` 3. Wire per-key limits into src/http/ratelimit.ts:48

## History
- 2026-03-02 18:40 — middleware done, per-key limits in progress.
```

---

## How it works

```
~/.claude/checkpoints/<project-slug>/
├── CHECKPOINT.md                     ← /checkpoint (structured, verified)
├── CHECKPOINT-2026-03-01_120000.md   ← each earlier /checkpoint, archived on rewrite
├── DECISIONS.md                      ← /decision log, append-only (never pruned)
├── BRIEF.md                          ← /brief (the task as confirmed; earlier ones BRIEF-<date>.md)
├── latest.md                         ← last compact summary, scratchpad removed
├── 2026-03-02_184012_<session>.md    ← every compact summary, full (last 10 kept)
└── <session>.transcript.jsonl        ← full pre-compact transcript (hardlink)
```

- **One folder per project.** The slug is the repo root, found with
  `git rev-parse --show-toplevel`, with every non-alphanumeric character replaced by
  `-`. Sessions started in `repo/` and in `repo/src/` share a folder.
- **Outside a repo, one folder per session.** A folder that is not a repo says nothing
  about the task: many sessions get opened in the same unrelated folder, and sharing it
  mixed their checkpoints and numbered two decisions alike. Unless the transcript shows
  a project below it (next point), such a session gets `<folder-slug>--session-<id8>`,
  and a new session there is told the newest one belongs to someone else.
- **Umbrella folders split by project.** A session started in a non-repo folder that
  holds many projects (`~/code` with `api/`, `web/`, …) is filed under the project it
  touched most, judged from the transcript's file paths and working directories. A new
  session there is pointed at the three newest project checkpoints below it. A
  worktree container under any name (`.wt`, `_wt`, `worktrees`) is looked inside, so
  the repo in it wins over the container.
- **Pinned per session.** The first project folder a session gets is pinned in
  `~/.claude/checkpoints/.sessions/<session id>`. Every later compaction, and the
  `/checkpoint`, `/summary` and `/brief` commands (through `$CLAUDE_CODE_SESSION_ID`),
  use it even after the session moves to another worktree or project, so one session's
  checkpoints never scatter. A pinned folder that was deleted is chosen afresh. The
  commands ask `checkpoint-dir.sh` for the folder, so they always agree with the hook.
- **Your session's work only.** `/checkpoint` carries forward, and `/summary` shows,
  only files whose `session:` line is this session; another session's checkpoint in a
  shared repo folder gets one line naming it.
- **Project picking at session start.** When the folder holds two or more git repos,
  a new session is told it is a workspace, not a project. Before its first edit or
  command, it settles which project the task is in: from your message if it names one
  or its files, otherwise by asking you in one line, with the five most recently active
  repos offered. Then it works from inside that project, so the project's `CLAUDE.md`
  applies and its checkpoints land in its own folder.
- **Never inside your repo,** so checkpoints never dirty a working tree or get
  committed by accident.
- **PreCompact** hardlinks the live transcript: it uses no extra disk while the
  original exists, and survives Claude Code's own transcript cleanup. It falls back to
  a copy across filesystems.
- **PostCompact** saves the summary Claude Code passes to the hook
  (`compact_summary`). It checks the summary for the four required sections and writes
  `latest.md` without the model's `<analysis>` scratchpad. Then it prunes old files.
- **SessionStart** (`compact`) points the fresh context at *its own* session's
  checkpoint, not whichever session compacted last. **SessionStart** (`startup`) adds
  a one-line pointer and nothing else.
- **Compact instructions** in `CLAUDE.md` shape the summary itself, so it includes
  *In progress*, *Not started*, *State of the world* and *Resume here*.
- The hook **always exits 0**. A failure inside it can never block a compaction.

## Configuration

Set these in the `env` block of `~/.claude/settings.json`:

| Variable | Default | Meaning |
|---|---|---|
| `HO_CHECKPOINT_KEEP` | `10` | Dated compact summaries kept per project |
| `HO_CHECKPOINT_DAYS` | `60` | Saved transcripts older than this many days are deleted |
| `HO_CONTEXT_WINDOW` | detected, else `200000` | Context window in tokens that `/compact-check` measures against |
| `HO_EVIDENCE_GATE` | `on` | `off` disables the evidence gate |
| `HO_BRIEF_GUARD` | `on` | `off` lets edits through to the brief's "Don't touch" paths |
| `HO_UPKEEP_QUIET` | `3` | Days a branch or worktree must be unused before `/upkeep` offers to tidy it |
| `HO_UPKEEP_ARCHIVE` | the project's folder in `~/.claude/upkeep/` | Where `/upkeep` moves archived files, for example a larger disk |
| `HO_ROADMAP_NOW` | `3` | Items allowed in the roadmap's Now |

| `HO_CHECKPOINT_AT` | `250000` | Context size in tokens at which the context watch asks the session to write its checkpoint before auto-compaction |

```json
{ "env": { "HO_CHECKPOINT_KEEP": "20", "HO_CHECKPOINT_DAYS": "30" } }
```

The context watch only works if Claude Code compacts on its own a little later. It does that
when a model's context reaches `modelSettings.<model id>.autoCompactWindow` in the same file,
for example `{ "modelSettings": { "claude-opus-5-5": { "autoCompactWindow": 300000 } } }`.
Keep it above `HO_CHECKPOINT_AT`, so the checkpoint is written first and the compaction then
happens mid-turn without stopping the work.

`CHECKPOINT.md`, its archived `CHECKPOINT-<date>.md` copies and `latest.md` are never pruned.

## Safety and privacy

- **Local only, with one exception you start yourself.** No telemetry, and no hook makes a
  network call. `/upkeep` checks online: it asks your project's own sites, GitHub (through
  `gh`), your package registry, endoflife.date, and the registry that holds your domain. Those
  services see the package names, the runtime versions and the domain. Ask for an offline check
  and nothing is sent.
- **No commands from a repo.** The upkeep profile holds commands that the check runs, so it is
  kept in `~/.claude/upkeep/`. A cloned project cannot bring its own.
- **Owner-only files.** Checkpoints and transcripts can quote anything from your
  session, secrets included, so the hook creates them with `umask 077` (folders
  `700`, files `600`).
- **Outside your repos,** in `~/.claude/checkpoints/`, so they can't be committed.
- **Bounded disk use,** through the retention limits above.
- **A safe installer:** it refuses to touch an invalid `settings.json`, backs up
  before every edit, never removes other tools' hooks, and leaves hand-written
  compact instructions alone.
- **Hardened input handling:** the session ID is reduced to `[A-Za-z0-9_-]` before
  it becomes part of a filename, so it can't escape the checkpoint folder.

Review [`hooks/checkpoint.sh`](hooks/checkpoint.sh) before installing. It's about 100
lines and it runs on every compaction. See [SECURITY.md](SECURITY.md) to report a
problem.

## Uninstall

```bash
./uninstall.sh
```

This removes the hook entries (other hooks are kept), the hook and helper scripts, the
compact instructions block, and every command you haven't edited (an edited one is kept). Your
checkpoints stay in `~/.claude/checkpoints/`, and your upkeep profiles and archived files in
`~/.claude/upkeep/`; delete those folders to remove them too, after a look at what is archived.

## Troubleshooting

| Symptom | Check |
|---|---|
| Anything seems off, or nothing happens | Run `/doctor`. It checks the install, wiring and settings, and `/cure` fixes what it finds. |
| Nothing appears in `~/.claude/checkpoints/` after a compact | Hooks load at session start, so start a new session after installing. Confirm the entries with `jq .hooks ~/.claude/settings.json`. |
| `latest.md` says `EMPTY SUMMARY` | Your Claude Code version passes no summary to `PostCompact`. The file lists the keys it did receive. Please open an issue with them. |
| `latest.md` says `FILLED` | The model skipped a required section and the hook rebuilt it (from the end of the file). Its State of the world covers git only, not servers or PRs. |
| `latest.md` says `INCOMPLETE` | The model skipped a required section and the hook had nothing to fill it from. The full transcript is beside it, so grep there for the missing details. |
| `/summary` reports drift | The checkpoint is older than the code. Run `/checkpoint`. |
| Two different folders map to one slug | Paths that differ only in punctuation (`a.b`, `a-b`) share a slug. This is a known limitation. |

## Development

```bash
bash tests/test-checkpoint.sh
bash tests/test-upkeep.sh
bash tests/test-upkeep-safety.sh
```

578 black-box tests run the real hook, helper scripts, installer and uninstaller against a temporary
`HOME`, so your own `~/.claude` is never touched. They cover hardlinks, retention,
session-aware pointers, path handling, permissions, installer idempotency and
uninstall, and what a hostile web page, an odd file name or a failing tool can do to a
clean-up. The files are independent, so they can run at the same time. CI runs them on Ubuntu
with ShellCheck; on macOS they are started by hand. See
[CONTRIBUTING.md](CONTRIBUTING.md) to add a skill.

## Roadmap

What is being worked on, what comes next and what will not be done is in
[ROADMAP.md](ROADMAP.md). Ideas and pull requests are welcome: open an issue describing the
problem you keep solving by hand.

## License

[MIT](LICENSE)
