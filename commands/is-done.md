---
description: Check this session's work against its definition of done, with fresh evidence for every criterion, and list exactly what is left and whose move it is
argument-hint: "[optional focus, e.g. 'only the live checks']"
---

Tell me what still stands between this session's work and done. Run the checks now; don't answer from memory. $ARGUMENTS

This command measures. It changes no project file, pushes nothing and deploys nothing. The only file it writes is the contract.

## 1. Find the contract

`bash ~/.claude/hooks/harnessoperator/done-contract.sh path`, from the session's working directory (umbrella rule as in `/checkpoint`). Every write to the contract goes through the same script: `… save` takes the whole file on stdin (`bash ~/.claude/hooks/harnessoperator/done-contract.sh save <<'EOF'` … `EOF`). Never the Write or Edit tool: Claude Code refuses files under `~/.claude` in some modes.

- **It exists:** use it.
- **It doesn't, but another session left an open one here** (`… others`): show its goal and ask one line, "Pick this up?" On yes, save a copy as this session's contract with `- continues: <old session>` added to the header, keeping its `id`; the old file is then no longer listed as open. A contract is never picked up without that yes.
- **Nothing:** read `~/.claude/commands/define-done.md` and follow its steps 2, 3 and 5 on the user's requests in this conversation, with `agreed: inferred`. Show the inferred definition above the report and ask the user to confirm or correct it. Still run the report against it.

**A plan is running:** if `$(bash ~/.claude/hooks/harnessoperator/checkpoint-dir.sh)/PLAN.run/` exists, run `bash ~/.claude/hooks/harnessoperator/plan-run.sh status <that folder>/PLAN.md` and put its summary line (steps done, running, failed, refuted, todo, next action) at the top of the report. Steps finishing is not done; the criteria below decide.

## 2. Check every criterion now

For each line under "Done means", in ladder order:
- Run its check. A command: quote its last line and exit code. A URL: the status and the thing looked for. A look: load the page at the stated width and measure or screenshot it. A PR: `gh pr view`. Pushed: `git log --branches --not --remotes --oneline`.
- An earlier `[x]` is checked again. Evidence from before the last edit, or from another commit, proves an older version.
- A check that cannot run yet (live, before the merge) is `unknown`, with what it waits for. A check you could not run is `unknown`, never `met`.
- A `user` criterion: check what can be seen (is the PR merged?), and don't do the user's part.

Then save the result into the contract: `[x]` or `[ ]`, plus one line under the criterion:
`  - evidence: <YYYY-MM-DD HH:MM> <short HEAD sha> — <quoted result, file path or status>`

## 3. Report

```
## Is it done? — <project> — <goal, short>  (<contract path>)
Target: <step> · Reached: <highest step with every criterion met> · <n> of <m> met · <n> waived · left: <n> agent, <n> yours

| # | criterion | state | evidence now | owner | next action |

### Left for the agent, in order
1. <the exact command or edit>

### Your move
- <the exact action, with its link or command>

### Drift
- <where the work went beyond or away from the contract>, or "None"
```

State is `met`, `unmet`, `unknown` or `waived`. Show every criterion, met ones too: the point is that nothing is assumed.

## 4. Leave the thread ready

Stop after the report: the answer to "is it done?" is never a deploy. The plan above is exact enough that one word starts it.
- **Everything met or waived:** say so in one line and offer `/done` to close the records.
- **Agent items left:** end with "Say `go` or run `/done` and I close my part." On `go`, follow `~/.claude/commands/done.md`.
- **Only the user's items left:** set the status to `your-move` and say what each one unblocks.

Rules: exact paths, SHAs, URLs and versions. Never print secret values. Never change a criterion's text here. If `harness-operator` MCP tools are available, send `report_status` with the one-line state.
