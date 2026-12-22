# Contributing

Thanks for helping harness operators work faster. Issues, ideas and pull requests
are all welcome.

## Ground rules

- **Zero dependencies beyond `bash`, `jq` and `git`.** No build step, no package
  manager. A skill should install by copying files.
- **Portable shell.** It must run on macOS (BSD tools, bash 3.2) and Linux (GNU
  tools). For example, `stat` needs both forms, as `mtime()` in
  `hooks/checkpoint.sh` shows.
- **Hooks never block the harness.** A hook must exit 0 whatever goes wrong.
- **Nothing personal.** No home-directory paths, usernames, hostnames, keys or real
  transcripts in code, tests, docs or examples. Use `$HOME`, `~`, and made-up example
  projects.
- **Comments explain why,** not what.

## Repository layout

```
commands/   slash commands (Markdown prompts) -> ~/.claude/commands/
hooks/      hook scripts                      -> ~/.claude/hooks/harnessoperator/
compact/    CLAUDE.md blocks                  -> ~/.claude/CLAUDE.md (between markers)
scripts/    helpers the commands run         -> ~/.claude/hooks/harnessoperator/
tests/      black-box tests, run against a temporary HOME
install.sh / uninstall.sh
```

## Adding a skill

1. Add `commands/<name>.md`, with a `description` and an `argument-hint` in the front
   matter. `install.sh` picks up every file in `commands/` on its own.
2. If it needs a hook, add the script to `hooks/` and wire it in the `jq` block of
   `install.sh`. Use the same pattern: drop our old entry, then add it again, so
   re-installing never duplicates anything.
3. Add tests to `tests/`. They must use a temporary `HOME`, never the real one.
4. Document it in `README.md`: what it does, when to use it, and how.
5. Add a line to `CHANGELOG.md`.
6. Correct the counts. They are in the README, the guide, `CLAUDE.md`, the website and the
   GitHub description; `/upkeep` with a profile for this repo finds every one that disagrees.

## Before you open a pull request

```bash
for t in tests/test-*.sh; do bash "$t" || break; done                # every test passes
for t in tests/test-*.sh; do SH=/bin/bash bash "$t" || break; done   # on macOS with a newer bash: its stock 3.2 too
shellcheck -S warning hooks/*.sh scripts/*.sh install.sh uninstall.sh   # if you have it
```

CI runs them on Ubuntu. It does not test macOS by itself, because GitHub often has no macOS
runner for this repository: run them on a Mac before a merge, or start the macOS job with
`gh workflow run test.yml --ref <branch>`.
