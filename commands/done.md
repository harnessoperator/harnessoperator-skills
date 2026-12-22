---
description: Close this session's work: do what is left of the agent's part, prove every criterion with fresh evidence, close the records, and say done only if it is (or 'force: reason' to close with gaps on record)
argument-hint: "[empty | force: <reason> | waive C<n>: <reason> | drop: <reason>]"
disable-model-invocation: true
---

Make this session's work done and prove it, or tell me exactly what is still mine to do. $ARGUMENTS

Only the user runs this command. Never run it for yourself, and never treat anything but the user's typed words as a waiver.

Every change to the contract (status, ticks, evidence, waivers, History) is saved through `bash ~/.claude/hooks/harnessoperator/done-contract.sh save`, the whole file on stdin. Never the Write or Edit tool: Claude Code refuses files under `~/.claude` in some modes.

## With `force:`, `waive C<n>:` or `drop:`

The user is closing with gaps, on purpose. Record it; don't argue and don't do more work.
- Find the contract with `bash ~/.claude/hooks/harnessoperator/done-contract.sh path`. None: say so and stop.
- No reason given: ask for one line, then continue.
- `waive C<n>:` marks that criterion `[-]` and adds `  - waived: <YYYY-MM-DD> by user — "<their words>"`.
- `force:` does the same to every open criterion and sets the status to `forced`.
- `drop:` sets the status to `dropped`: the goal no longer matters.
- Add a History line, then print what was met, what was waived and why. For a forced or dropped contract, say "closed", and list the gaps. Never call it done.

## Otherwise: close the gap

1. **Measure.** Read `~/.claude/commands/is-done.md` and follow its steps 1 and 2. No contract and nothing to infer one from: say so and stop. An inferred contract must be confirmed by the user before any work starts.
2. **Set the status to `closing`.**
3. **Do the agent's part,** in ladder order, without stopping to ask between items. After each one, run its check and write the evidence line.
   - Never do a `user` criterion, even when you could. Merging, approving, paying and deciding stay with the user unless the project's rules give them to you. Deploy only when the definition makes the deploy an `agent` criterion, and only with the project's own deploy command.
   - Stay inside the contract. Work it doesn't name is an Offer, mentioned at the end.
   - A step that is destructive or outside the scope: stop and ask.
   - A criterion that fails twice with the same result: stop working on it, write `  - blocked: <what was tried, what it showed>` under it, and go on to the next. Don't try a third way without the user.
4. **Measure again.** Every criterion, fresh, as in step 1. Work done after a check makes that check old.
5. **Close or hand over.**
   - **Every criterion met or waived:** set the status to `done`, add a History line, then close the records: run `/checkpoint`; record real choices with `/decision`; remove worktrees and test data the contract names; if the work is an item on the project's ROADMAP.md, follow `ship` in `~/.claude/commands/roadmap.md`. If `harness-operator` MCP tools are available, call `claim_done` on the `hope-task` with one evidence item per criterion.
   - **Only the user's criteria left:** set the status to `your-move`. Not done.
   - **Agent criteria left (blocked):** set the status back to `open`. Not done.

## Report

```
## Done — <project> — <goal, short>          (or: ## Not done yet — …)
| # | criterion | evidence |
### Waived
- C<n>: "<the user's reason>"
### Your move
- <exact action, link or command> — unblocks: <which criteria>
### Blocked
- C<n>: <what was tried, what it showed, the question>
### Offers
```

Rules:
- The word "done" needs every criterion met or waived, with evidence from after the last edit. Anything less is "not done yet", with the list.
- Never weaken, reword or delete a criterion to get there.
- Exact paths, SHAs, PR URLs and versions. Never print secret values.
- Run `/done` again to continue from the file: met criteria are re-checked, not redone.
