# Security

## What these skills touch

- **They read** the hook payload that Claude Code passes on stdin: the session ID,
  the working directory, the transcript path and the compact summary.
- **They write** only under `~/.claude/checkpoints/` and `~/.claude/upkeep/` (owner-only,
  `umask 077`), plus the `ROADMAP.md` that `/roadmap` keeps in your project and, for a
  clean-up you approved, `refs/archive/` in that project's git. The
  installer also writes to `~/.claude/commands/`, `~/.claude/hooks/harnessoperator/`,
  `~/.claude/settings.json` and `~/.claude/CLAUDE.md`, and backs each file up first.
- **No hook makes a network call,** and there is no telemetry. One script does, when you run
  it: `/upkeep` with its online check asks your project's own sites, GitHub (through `gh`),
  your package registry, endoflife.date, and the registry that holds your domain.
- **`/upkeep` runs commands from its profile,** which is why the profile is kept in
  `~/.claude/upkeep/` and never read from a repo. Addresses in your sitemap are asked only
  when they are on your own site, and names from outside (branches, files) are quoted in
  every command it prints.

Checkpoints and saved transcripts can contain anything that appeared in your
sessions, including secrets you pasted or printed. Treat `~/.claude/checkpoints/` like
your shell history: don't sync it to shared storage, and don't attach it to issues.

## Reporting a vulnerability

Please **don't open a public issue** for a security problem. Use GitHub's
**Report a vulnerability** button on the repository's *Security* tab, which opens a
private advisory. Include the steps to reproduce and the version or commit.

You'll get an answer within a few days. Fixes are released as soon as they are ready
and credited in the changelog, unless you'd rather not be named.
