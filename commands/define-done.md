---
description: Define what done means for this session (goal, checkable criteria, how far it must go, who owns each step) and save it so it survives compaction
argument-hint: "[the goal, e.g. 'make this project work great on mobile' — empty = show the current definition]"
---

Write down what "done" means for the work in this session, as criteria anyone can check, so neither of us has to guess when to stop. Goal: $ARGUMENTS

Run every command from the session's working directory. In an umbrella folder (not a git repo, holding several projects), run them inside the project the work is in, the same rule `/checkpoint` uses.

## 1. Find the contract

`bash ~/.claude/hooks/harnessoperator/done-contract.sh path` prints this session's contract file. `… open` lists its open criteria. Every write to the contract goes through the same script: `… save` takes the whole file on stdin (`bash ~/.claude/hooks/harnessoperator/done-contract.sh save <<'EOF'` … `EOF`). Never the Write or Edit tool: Claude Code refuses files under `~/.claude` in some modes.

- **No goal given, a contract exists:** show it with its path and stop.
- **No goal given, none exists:** take the goal from the user's requests in this conversation, quoted, and continue. Nothing to take it from: ask for it in one line and stop. A session may run without a definition; this is how it gets one later.
- **A goal given, a contract already open:** if the argument starts with "also" or "+", add criteria to it. Otherwise ask one line: replace the open one, or add to it? On replace, run `… archive dropped` (or `… archive done` if every criterion was met): it moves the old file aside with that status.
- **A `BRIEF.md` written in this conversation** (`/brief`): lift its "Done means", scope and assumptions instead of working them out again. The brief is the whole recipe; this definition is only the result it must reach and how it is judged.

## 2. Look before you write

Read just enough to name real pages, commands and URLs: the project's `CLAUDE.md`, its test and build commands, where it is deployed, and the decision log (`bash ~/.claude/hooks/harnessoperator/decision-log.sh list`). Stop as soon as every criterion can name a real check.

## 3. Turn the goal into criteria

1. Quote the goal word for word. Never strengthen it.
2. Turn each vague word into two or three things an outsider could observe. "Great on mobile" is not a check; "no page scrolls sideways at 360 px" is.
3. Set the target: the furthest step this session can reach by itself.

   `agreed → built → checked → integrated → live → proven → closed`

   Work that gets deployed targets `closed`: it is live, each criterion was checked on the live thing, and nothing is left dangling (PR merged, records updated, worktree and test data removed). A plan, research or a mock-up targets `checked`, plus the user's decision.
4. Add one criterion for each step up to the target that the code alone does not cover: pushed, PR open, merged, live, proven on live, records closed. Follow the project's own rules on who merges and who deploys. With no rule, merging is the user's, and deploying is the agent's only when the project has its own deploy command or script; otherwise it is the user's. Either way the owner is written in the definition, so the user changes it with one reply.
5. Give every criterion an owner: `agent` (this session can do it), `user` (only the person can: merge, approve, sign in, decide, pay), or `external`.
6. Things you would suggest but nobody asked for go under Offers. They never count.

Keep it to about nine criteria. If there are more, the goal is two goals: say so.

## 4. Ask only when it changes the work

Propose; don't interrogate. Ask a question only when:
- no observable outcome can be derived from the goal;
- two readings differ in the target or in more than about an hour of work;
- only the user knows it: which pages or devices matter, where live is, whether you may deploy or merge, a number nobody stated;
- the goal contradicts a settled decision or the project's rules.

At most three questions, in one message, each with the default you would pick. Everything else goes under Assumptions. Never invent a pass mark silently: it is a question or a listed assumption.

## 5. Write it

Save it with `… save`, in exactly this shape. Hooks read it.

```
# Done — <project> — <YYYY-MM-DD HH:MM>
- id: <12 hex characters: `od -An -N6 -tx1 /dev/urandom | tr -d ' \n'`; keep the old id when adding>
- session: <the file's name without .md>
- folder: <absolute project root>
- status: open
- target: <one step from the ladder>
- agreed: confirmed | assumed
- hope-task: -

## Goal
"<the user's words>"

## Done means
- [ ] C1 · <agent|user|external> · <step> · <command|url|look|pr|pushed|clean|file|user> — <what must be true>
  - check: <how to see it; every command in backticks>
  - from: user | rule (<which rule or file>) | inferred

## Offers
## Out of scope
## Assumptions
## Open questions
## History
- <YYYY-MM-DD HH:MM> — defined
```

Rules:
- Each criterion is one line an outsider can check, with a check that names a real command, URL, viewport or PR. Put commands in backticks: the evidence gate checks they ran after the last edit before a turn may call the work done.
- Never reuse or renumber an id. A criterion that no longer applies is waived by the user (`/done waive C3: reason`), not deleted.
- Only the user's words change a criterion, its owner or the target. Record each change under History with their words quoted.
- With open questions the status is `draft` until they are answered.
- Never put secret values in it. The folder is outside the repo, so it is never committed.
- If the `harness-operator` MCP tools are available, call `create_task` with the goal as title, the criterion texts as `done_when` and the folder, and put the task id in `hope-task`. If they are not, skip this without comment.

## 6. Show it

Show the goal, the target and the criteria as a short list with owners, then the path.
- **Open questions:** ask them and wait.
- **None:** set `agreed: assumed` and say in one line, "Correct anything, or I carry on." Then carry on. Don't wait for a yes. When the user later says yes, set `agreed: confirmed`.

From here the contract decides what done is. `/is-done` measures the gap; `/done` closes it.
