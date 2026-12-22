# harnessoperator-skills

**Claude Code add-ons for people who run AI coding agents all day. Four groups: Remember (work survives compaction and new sessions), Prove (agree the task, check every claim), Run (swarms, context audit, /doctor and /cure) and Keep (/upkeep and /roadmap: the project stays good after it ships). Part of the Harness Operator project.**

Read [README.md](README.md) first; this file is the orientation and the rules.

## Commands

```bash
./install.sh
./uninstall.sh
bash tests/test-checkpoint.sh
bash tests/test-upkeep.sh
bash tests/test-upkeep-safety.sh
```

## Layout

`commands/` (22 files) · `compact/` (1 file) · `docs/` (1 file) · `hooks/` (5 files) · `scripts/` (18 files) · `tests/` (3 files)

## Where the detail is

README.md covers: Why · Quick start · How to use them · How it works · Configuration · Safety and privacy · Uninstall · Troubleshooting · Development · Roadmap · License.
Other docs: `ROADMAP.md` (what comes next; `/roadmap` keeps it), `docs/GUIDE.md` (every skill, fourteen use cases, why), `CONTRIBUTING.md`, `SECURITY.md`. Keep the guide's counts and skill list in step when a skill is added.

## Rules

1. No secret, key or token is ever committed to this repository.
2. Code comments explain *why* and what is going on, in full sentences, so a human or an agent can pick the code up cold. English only.
