---
description: Turn an agreed idea and definition of done into a detailed step-by-step plan - every step and substep with title, short description, instructions for the AI, purpose, what it needs, and a binary check - then stop for approval
argument-hint: "[optional focus or changes, e.g. 'split step 3 finer' - empty = plan from the open brief and definition of done]"
---

Turn what is agreed (the idea and what done means) into a plan so detailed that any agent could carry it out cold, and so explicit about needs that `/prepare` can gather everything before work starts. Nothing is built here. $ARGUMENTS

`/plan` does not invent its own inputs. It reads the files `/idea`, `/brief` and `/define-done` write, and it writes one more: `PLAN.md`, beside `BRIEF.md`. `/prepare`, `/is-done`, `/done` and `/checkpoint` pick it up from there.

Run every command from the session's working directory. In an umbrella folder (not a git repo, holding several projects), settle which project first and run them inside it, the same rule `/checkpoint` uses.

## 1. Find the inputs

- The folder: `d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)`. Read `$d/BRIEF.md` if it exists (its Goal, Plan, Research, scope, Don't touch, Assumptions).
- The definition: `bash ~/.claude/hooks/harnessoperator/done-contract.sh path`, then read it. Its criteria (C1, C2 ...) are what the plan must reach.
- An earlier `$d/PLAN.md` and arguments that read as changes ("split step 3", "add X"): update that plan, keep every id, show only what changed, stop for approval again. Never renumber.
- **Neither a brief nor a definition exists:** say so in one line and offer `/idea <the idea>`. Stop. A plan without an agreed "done" has nothing to be checked against.
- A brief with a rough `## Plan` is the seed, not the answer: refine it, don't copy it.

Read the project's `CLAUDE.md` and its decision log (`bash ~/.claude/hooks/harnessoperator/decision-log.sh list`) so the plan contradicts no settled choice.

## 2. Attack the premise first

Before any step, test whether doing the idea as stated gets the user what they want. In at most five lines: the premise you found, the strongest counterexample or cheaper way to the same outcome, and your verdict (holds, or what to change). If it fails, say so and propose the corrected plan; the user decides. Also restate the goal in your own words and list the top three assumptions the plan rests on, so a misreading shows up now.

## 3. Build the plan

Phases are optional. Steps are numbered `1, 2, 3`; substeps `1.1, 1.2`. Split until a substep is one thing an agent can do and check in one sitting. A step with no substeps is fine when it already is that small. Order by dependency; mark steps that can run side by side.

Every step and substep carries these fields, all of them, in this order:

- **Title:** a short verb phrase.
- **What:** one or two sentences: the change, in plain words.
- **For the AI:** how to do it: real files, commands, URLs, the approach to take, the traps to avoid, what must stay untouched. Enough that a fresh agent needs no further question.
- **Why:** the purpose: which criterion or which later step this serves, and what breaks without it.
- **Needs:** everything this step requires to be finished the best possible way. Be exhaustive, concrete and honest; this is what `/prepare` gathers. Use these kinds, each need with its exact name:
  - `info`: facts or decisions only the user has (a number, a choice, a deadline).
  - `access`: accounts, sign-ins, hosts, repos, permissions. Name the credential or key, never its value.
  - `files`: inputs, assets, data, fixtures, references; where they are, or where they must come from.
  - `tools`: CLIs, packages, MCP servers, skills, models, browsers, with versions that matter.
  - `environment`: folders, branches, ports, test data, a clean state.
  - `approvals`: what needs a yes before it happens.
  - `time`: anything slow, queued or rate-limited.
  - `none`: write it explicitly; never leave the field out.
- **Check:** a binary pass/fail an outsider can run or see: a command and its expected result, a URL and what it must show, a viewport and a measurement. "Works well" is not a check. Prefer a deterministic check (test, type check, lint, a script's exit code) over a human look; a step whose check is a look says so. Put commands in backticks.
- **Door:** `two-way` (undoable: a draft, a local edit) or `one-way` (send, publish, delete, deploy, pay, migrate). Every one-way door also names who approves it.
- **Covers:** the criteria it moves (C1, C3). A step that covers no criterion is either out of scope or an Offer; say which.

Then, after the steps:

- **Coverage:** a table criterion → steps. A criterion with no step, or a step with no criterion, is fixed or explained before showing.
- **Risks:** each with what would show it early.
- **Rejected:** alternatives, one line each, with why.
- **Out of scope:** copied from the brief, plus anything the plan deliberately skips.

Keep the whole plan proportionate: about twelve top-level steps at most. Over that, the goal is two goals: say so and plan the first.

## 4. Save it

Archive any earlier plan and print the path, the same pattern `/brief` uses:

`d=$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh); [ -f "$d/PLAN.md" ] && mv "$d/PLAN.md" "$d/PLAN-$(date -r "$d/PLAN.md" +%F_%H%M%S).md"; echo "$d/PLAN.md"`

Write `PLAN.md` there in this shape:

```
# Plan — <project> — <YYYY-MM-DD HH:MM>
- brief: <path or "none">
- definition: <contract path>
- status: draft | approved

## Goal
"<the user's words, quoted>"

## Premise check
<the 3-5 lines from step 2>

## Steps
### 1. <Title>
- What: …
- For the AI: …
- Why: …
- Needs: <kind>: <name> · <kind>: <name>   (or: none)
- Check: …
- Door: two-way | one-way (approver: …)
- Covers: C1, C2
#### 1.1 <Title>
- (same fields)

## Coverage
| criterion | steps |

## Risks
## Rejected
## Out of scope
## History
- <YYYY-MM-DD HH:MM> — drafted by /plan
```

No secret values anywhere. The folder is outside the repo, so the plan is never committed.

## 5. Show it and stop

Show the plan in chat in the same shape (compact where long), then its path. Open questions first, if any: at most three, each with the default you would pick. Otherwise one line: "Approve the plan, or change anything?"

**Stop and wait.** Silence, a question back, or "interesting" is not approval: answer it and wait again. Changes: apply them (keep ids, add a History line quoting the user's words), show what changed, stop again.

On a clear yes: set `status: approved`, add a History line quoting the user's words, and end with one line: "Next: `/prepare` gathers everything the plan needs." Start no step and gather nothing here. Building starts only after `/prepare`, or the user saying to skip it.

Rules:
- The user's words are quoted, never strengthened. Never put your preference in as their requirement.
- Every field on every step. A missing Needs line is a defect: `/prepare` can only gather what the plan names.
- Exact paths, commands and URLs. Mark any claim you could not check as UNVERIFIED.
- Never merge, deploy, publish, send or spend as part of planning.
