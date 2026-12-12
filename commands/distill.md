---
description: Turn finished work into a skill that can do it again from a different starting point - rebuilds the path that worked from the saved sessions, separates what changes per run from what doesn't, and writes the skill with its scripts, checks and gotchas, proven by a cold read
argument-hint: "<project folders, keywords or session ids> [as <skill-name>] | update <skill-name> | check <skill-name>"
---

Turn work that is finished into a skill that does it again, for a different starting point, without the tries that failed the first time. What to distill: $ARGUMENTS

If it's empty, distill this session's work. `update <skill-name>` and `check <skill-name>` are at the end.

The value of the skill is the experience, not the description of the result. A model can already build "a website"; what it cannot know is the order that worked here, the three approaches that failed first, what the user sent back and why, and which script finally did it. Keep exactly that.

## 1. Gather

Choose a short kebab-case pack name, then run, with every folder, keyword or session id the user gave (for this session: its working folder and its session id):

`bash ~/.claude/hooks/harnessoperator/distill-gather.sh <pack-name> <term>...`

It finds the transcripts, checkpoints, decision logs, memory notes and project folders that belong to the work, and writes an evidence pack to `~/.claude/distill/<pack-name>/evidence/`. If it found sessions that are clearly other work, run it again with narrower terms. If it found none, ask for the project folder and stop.

## 2. Read, in this order

1. **Checkpoints and `DECISIONS.md`** from `sources.md`: the newest `CHECKPOINT.md` whole, the older ones for how the plan moved. They were verified when written.
2. **`asks.md`, whole.** The first messages are the goal. Every later one is a change of direction, a correction or an approval. Corrections are the quality bar; approvals mark where a human had to decide.
3. **`files.tsv`.** The most rewritten files are where the work was hard. A script written once and run often is tooling to keep. Open the ones that still exist: what is on disk now is the truth about what was built.
4. **`commands.tsv` and `tools.tsv`:** the order things were really done in, and which tools, skills, services and subagents did them.
5. **`errors.md`:** the dead ends. For each cluster of failures, find what replaced it.

Never read a transcript whole. When a stage's reason is unclear, search the transcript for it, as `sources.md` shows. With many sessions and subagents available, give each subagent one session's evidence and the questions of step 3.

## 3. Rebuild the path that worked

Write `~/.claude/distill/<pack-name>/map.md`:

- **Stages, in the order they would be done next time,** which is rarely the order they happened in. Per stage: what goes in, what is done, with which tool or script, what comes out, and the check that proved it. Each row cites its evidence: a file, a commit, a checkpoint line, a message's timestamp.
- **Dead ends.** What was tried, why it failed, what replaced it. One line each.
- **The quality bar.** Every correction that changed the result, in the user's words. Never strengthen them.
- **Decisions,** with their reasons, by D-number where logged.
- **What it needs.** Accounts, services, CLIs with versions, models, and keys by name only.
- **Human gates.** Every point where the user had to choose or approve.

Then sort every concrete value in the work into one of four kinds. This is the step that makes the skill reusable, so do it for all of them: names, domains, languages, colours, texts, prices, paths, model names, counts.

| Kind | Means | Becomes |
|---|---|---|
| **Constant** | True for every run | Written into the skill |
| **Input** | Different for every run | A named input, with the source run's value as its example |
| **Choice** | A person decided it, and could decide otherwise | A question at that stage, with what was chosen here as the default and why |
| **Accident** | Only happened this time: a typo fixed, an outage, a detour | Dropped; a gotcha only if it can happen again |

Mark what you inferred and did not see evidence for as `UNVERIFIED`.

## 4. Agree it with the user

Show, short: the stages (one line each), the inputs, the choices, what you're dropping, the skill's name, and where it goes: `~/.claude/skills/<skill-name>/`, or the project's `.claude/skills/` if the user wants it shared with that repo. Ask at most three questions, each with a default:

1. What is different next time? (Confirms the inputs. The default is your list.)
2. What is the next real run? (It becomes the cold-read test in step 6. The default is one you make up.)
3. Anything in the stages that was a one-off?

Wait for the answer. Several unrelated projects in one request make one skill each; say so and take them in turn. Several runs of the same kind make one skill, and where they differ is a Choice.

## 5. Build the package

```
<skill-name>/
  SKILL.md            when to use it, Inputs, Stages, Human gates, how to finish (short)
  inputs.example.md   the intake form: every input, what it is, the source run's value
  references/         one file per stage that needs more than a few lines;
                      gotchas.md (the dead ends); decisions.md
  scripts/            preflight.sh, then the proven tooling, one job per script
  templates/          starter files a run copies
  examples/           pieces of the source run worth showing
  PROVENANCE.md       sessions and dates it was distilled from, what was left out,
                      what is UNVERIFIED, one line per later update
```

Rules for writing it:

- **`SKILL.md` stays short** and has these sections: Inputs, Stages, Human gates. The description in its front matter says what the skill makes and the words a user would use to ask for it. Stage detail goes to `references/`, and `SKILL.md` says when to open each file. A file nothing points to is never read.
- **Every stage is input → action → output → check.** The check is a command where one exists. Where only a person can judge, it's a human gate that says what to show them.
- **A run starts with intake.** The skill collects the inputs first, asks only for the ones it cannot find, and writes them to `inputs.md` in a run folder. It keeps a `RUN.md` there with one line per stage, ticked with its evidence, so a run survives compaction. Tell it to use `/define-done` with the stage checks when that command is installed.
- **Copy the script that worked; don't write it again from memory.** Take the last version on disk, replace the source run's values with arguments or environment variables, keep its error handling, add a usage line. `scripts/preflight.sh` checks every tool, version and key the run needs, by name, and says how to get each missing one.
- **Gotchas are written as orders with their reason:** "Don't X: it failed with Y. Do Z." Put each one in the stage where it bites, and all of them in `references/gotchas.md`.
- **Human gates stay human.** Publishing, sending, deploying, merging, spending and deleting were approved for the source run only. The skill asks again at each one, every run.
- **Secrets by name, never by value.** If the evidence shows a value, leave it out and don't repeat it in your replies.
- **Don't invent options.** One run proves one path. Where the work was done one way, the skill says that way, not three alternatives nobody tried.
- **Write it for a reader who starts cold:** full sentences, exact commands, no "as before", nothing that only makes sense with this conversation in view.

Never put a distilled skill in a public repository without the user saying so: it holds how their business is run.

## 6. Prove it

1. **Check the package.** Pass every Input's source-run value as a forbidden word:
   `bash ~/.claude/hooks/harnessoperator/distill-check.sh <skill-folder> --forbid "<value>" ...`
   Fix every FAIL, and every WARN you can't justify.
2. **Run what is safe to run:** `preflight.sh`, and each script's dry run or read-only mode. Never re-run a stage that publishes, sends or spends to test it. In `PROVENANCE.md`, list which scripts ran after they were generalized and which did not.
3. **Cold read.** Give a fresh subagent only the skill folder and the next run's starting point from step 4. It must not see this conversation. Ask it to write the run plan stage by stage and list every place it had to guess, every input it missed, and every command it could not run as written. Fix each gap in the skill and repeat once. Without subagents, read the package top to bottom yourself as that reader and say that this was the weaker test.

## 7. Report

The skill's path; the stages and inputs in one line each; scripts proven and not; cold-read gaps fixed and left; anything `UNVERIFIED`; and the line the user types to start the next run.

## `/distill update <skill-name>`: the skill learns from each run

After a run made with the skill, gather that run's sessions (step 1), read them (step 2) and compare with the skill: stages that went differently, inputs it had to ask for that weren't listed, new dead ends, corrections the user made again. A correction made twice means the skill didn't carry it: move it higher and make it a check. Edit the skill, add one dated line to `PROVENANCE.md`, and run step 6 again.

## `/distill check <skill-name>`

Run step 6 on the skill as it is, change nothing, and report.
