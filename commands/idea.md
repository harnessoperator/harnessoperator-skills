---
description: Start new work from an idea in your own words - researches it deeply (code, web, primary sources), writes a plan and proposes what done means, then stops for you to approve or change both; on approval saves them as the brief and the definition of done
argument-hint: "<the idea, in your own words, e.g. 'let customers pay in instalments'>"
---

Take this idea from a sentence to an agreed plan and an agreed definition of done. Nothing is built until the user approves. The idea: $ARGUMENTS

If it's empty, ask in one line what the idea is and stop.

`/idea` does not invent its own formats. It ends in the same two files `/brief` and `/define-done` write, so `/is-done`, `/done`, `/checkpoint` and the hooks pick them up unchanged. Read `~/.claude/commands/brief.md` and `~/.claude/commands/define-done.md` now, fresh, before step 1: their folder rules, file shapes and save commands are the ones used below. Don't work from memory of them.

Run every command from the session's working directory. In an umbrella folder (not a git repo, holding several projects), settle which project the idea belongs to first and run them inside it, the same rule `/checkpoint` uses. An idea for a project that does not exist yet uses the folder it will live in.

## 1. Take the idea as given

Quote it word for word. Never strengthen it, and never turn your own preference into the user's requirement. Note what the idea leaves open.

Then map the user's loose phrases to the terms a professional in that craft would use, following the "Your words → the terms" rule in `/brief`, or "None" when the idea already names things precisely. The research in step 3 searches with the terms, which finds better sources than the user's phrasing would. A phrase with two readings is a question for step 2 only if the readings lead to different research; otherwise it waits in Open questions. Revise the mapping after step 2's answer.

## 2. Ask only what blocks the research

Ask now only when the answer changes where the research goes: two readings of the idea lead to different subjects, or only the user knows a fact the whole plan rests on (which product, which users, a budget or a deadline nobody stated). At most three questions, in one message, each with the default you would pick. Wait for the answer.

Everything else is not asked now: it becomes an Assumption in the proposal, where the user can veto it with the rest.

## 3. Research it deeply

Go to the bottom of the subject before planning. Look at each of these that applies:
- **The code.** The project's `CLAUDE.md`, its decision log (`bash ~/.claude/hooks/harnessoperator/decision-log.sh list`), the files the idea touches, how similar things are already done, the test, build and deploy commands.
- **Primary sources.** Official docs, specs, standards, changelogs, pricing and limits pages, the source of a library. Prefer them over posts about them, and note the date of anything that changes.
- **Prior art.** How others solved it, what went wrong for them, and what the obvious approach misses.

Independent strands can run in parallel subagents; each brings back findings with sources, not file dumps.

Every finding names its source (`path:line` or a URL) and says whether you checked it or inferred it. A finding you could not check is labelled so; it is never stated as fact. Stop when every step of the plan and every check of done can rest on a finding.

## 4. Write the plan

Ordered steps, about twelve at most. Each step says what changes, where (real files, services, commands) and how it is checked. Then:
- the risks, each with what would show it early;
- the alternatives you considered and rejected, one line each, with why;
- what is out of scope.

If the idea is really two ideas, say so and plan the first; the second goes under Offers.

## 5. Propose what done means

Follow `/define-done`'s step 3: criteria an outsider can check, each with an owner (`agent`, `user`, `external`), a step on the ladder and a check that names a real command, URL, viewport or PR. Set the target as it says. Who merges and who deploys follows the project's rules. With none, merging is the user's, and deploying is the agent's only when the project has its own deploy command or script; otherwise it is the user's. About nine criteria at most. Ideas nobody asked for go under Offers and never count.

## 6. Show the proposal and stop

Show, in this order:

```
## Idea — <project> — <the idea, short>
"<the user's words>"

### Your words → the terms
- "<loose phrase>" → **<term>**: <one line on what it means here>
Or "None: the idea already names things precisely."

### What the research found
- <finding> — <source> (checked | inferred)

### Plan
1. <step> — <where> — check: <how>
Risks · Rejected · Out of scope

### Done means (target: <step>)
- C1 · <owner> · <step> · <kind> — <what must be true> — check: `<command>`

### Assumptions
### Offers
### Open questions
```

Before asking, run `bash ~/.claude/hooks/harnessoperator/done-contract.sh path` and `… open`. If this session already has an open definition, add to the approval line: "An open definition exists (<its goal>): replace it, or add to it?" so approval needs one answer, not two.

Then ask one line: "Approve, or change anything in the plan or in done?"

**Stop here and wait for the answer.** Write no project file, save no brief and no definition, start no build. Silence, a question back, or "looks interesting" is not approval: answer it and wait again.

## 7. On approval, save both

Approval is the user saying yes, or giving changes together with a yes. Apply every change first, quoting the user's words. Changes without a yes: apply them, show the changed parts again, and stop again.

Every open question must be answered first, or turned into an Assumption with the user's agreement; while any stays open, the definition is saved with `status: draft` and nothing is built.

1. **The brief.** Locate the folder and archive any earlier brief with `/brief`'s step 3 command, then write `BRIEF.md` in `/brief`'s shape, with two more sections after `## Goal`:
   - `## Plan`: the approved steps, numbered.
   - `## Research`: the findings the plan rests on, with their sources, ten lines at most.

   Its "Done means" lists the same checks as the definition below, one line each, with each command in backticks, so the evidence gate holds "done" to them. The task line is the idea, quoted. Focus is the user's focus if they gave one, otherwise "None given". `## Your words → the terms` sits where `/brief`'s shape puts it (after Focus) and holds the mapping as approved, or `/brief`'s "None: …" line. The brief may run past `/brief`'s 45 lines by the plan's length; the other sections stay short.
2. **The definition of done.** Follow `/define-done`'s steps 1 and 5: its rule for a contract that is already open (ask: replace it, or add to it?), its exact file shape, and `bash ~/.claude/hooks/harnessoperator/done-contract.sh save` with the whole file on stdin. Never the Write or Edit tool for it: Claude Code refuses files under `~/.claude` in some modes. Take `session:` from the file name `… path` prints and a new `id` from the `od` line in its shape. Set `agreed: confirmed` and `status: open` (or `draft`, as above). `/define-done`'s `create_task` rule applies here too. Its Goal is the idea, quoted. Add a History line: `- <YYYY-MM-DD HH:MM> — defined by /idea; approved: "<the user's words>"`.
3. **Confirm.** Print both paths and the criteria count in two lines.

Then start on the plan's first step, unless the user said to plan only. From here the brief is the recipe and the definition decides when it is done: `/is-done` measures the gap, `/done` closes it.

Rules:
- Never strengthen the user's words, and never put your preference in as their requirement.
- Every finding has a source, and anything unchecked is labelled.
- Exact paths, commands and URLs. Never put secret values in the brief or the definition.
- Never merge, deploy, publish or send before approval. After it, the definition's owners decide who does each step.
