# Roadmap

Reviewed: 2026-12-22

What each part means: **Now** is being worked on, three at most. **Next** is understood and
worth solving. **Later** is worth remembering, and is let go after 180 days unless someone
argues for it again. `/roadmap` keeps this file; `bash scripts/roadmap.sh check` checks it.

## Now
### R1 — A project that shipped slowly stops being true, and nobody notices
- why: this project had 20 commands while its website said 17 and its GitHub page said 10
- done when: `/upkeep` and `/roadmap` are merged and installed, and `upkeep.sh check --online` on this repo shows no false public fact
- since: 2026-12-22

### R2 — On Ubuntu 26.04 two sessions can get the same decision number or plan step
- why: `decision-log.sh` and `plan-run.sh` use `mkdir` as their lock, and on that system two callers can both succeed; the tests for it have failed on `main` since mid-December, while macOS passes
- done when: both locks hold there, and the last run on `main` is green on both systems
- since: 2026-12-22

## Next
### R3 — The website and the guide describe an older version of the skills
- why: harnessoperator.io says 17 commands and 280 tests; the skills index was last corrected two releases ago

### R4 — Nobody can tell which release they have, or what they are missing
- why: 0.5.0 is from 2026-12-16; `/plan`, `/prepare`, `/router`, `/upkeep` and `/roadmap` are only on `main`

### R5 — It is not known when a router beats a plain index
- why: routers were measured against cards alone, never against an index, search or embeddings on needs written by someone else

## Later
- R6 · added 2026-12-21 · The router treats "cutting" and "cut" as different words
- R7 · added 2026-12-21 · A router does not say when its source has changed since the cards were written

## Not doing
- A scheduler inside the pack: `/upkeep` reminds at session start, and Claude Code has its own schedules (2026-12-22)
- Deleting anything during upkeep: archives cost little, and a wrong delete costs trust (2026-12-22)

## Shipped
- R0 · 2026-12-21 · An agent finds the right item in a source too big to read (`/router`)
