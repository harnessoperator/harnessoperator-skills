---
description: Keep one short, honest roadmap in the project (Now, Next, Later, Not doing) - build it from real evidence, add to it, start and ship items, and let go of what nobody would argue for today
argument-hint: "[empty = review | add <problem> | start <R#> | ship <R#> | drop <R#>: <reason>]"
---

Keep this project's roadmap short and true. What to do: $ARGUMENTS

The roadmap is `ROADMAP.md` in the repo, where every person and agent finds it. `bash ~/.claude/hooks/harnessoperator/roadmap.sh path` prints where it is or should go, `check` finds what is wrong with it, `next` gives the next free id.

```
# Roadmap

Reviewed: 2026-12-22

## Now
### R4 — New users don't know the export exists
- why: 9 of 14 support mails in November asked for it
- done when: a new user finds it without help, 5 of 5 in a test
- since: 2026-12-20

## Next
### R5 — Imports over 50 MB fail
- why: two customers split their files by hand every week

## Later
- R6 · added 2026-12-01 · Teams want to share one workspace

## Not doing
- R3 · A mobile app: the site works on phones and nobody asked (2026-12-01)

## Shipped
- R2 · 2026-12-18 · Exports keep their column order
```

What each part means:
- **Now:** being worked on, three at most. Each says why, when it is done, and since when. More than three means nothing is first.
- **Next:** the problem is understood and worth solving; the solution may still be open.
- **Later:** worth remembering, nothing more. One line each, ten at most. After 180 days it is argued for again or let go: an important problem comes back by itself.
- **Not doing:** the refusals, with the reason. It stops the same idea from being argued every month.
- **Shipped:** the last five, in the words of the person who benefits. The changelog has the rest.

**Write problems, not features.** "New users don't know the export exists" can be solved in an hour or a month; "add onboarding wizard" has already decided, without asking why. The way to solve it is `/idea` or `/brief`, when the item starts. **No dates,** except one the outside world set (a law, a contract, a runtime's end of support), named with its source.

## Review (no arguments)

1. `roadmap.sh check`, then read the roadmap. None yet: build the first one below. In another shape: it is somebody's work, so show how its items would map, and convert only on a yes.
2. **Gather what is new** since `Reviewed`: "Not started" and "In progress" in this project's checkpoint (`checkpoint-dir.sh` prints the folder), open issues and pull requests, the last `/upkeep` report, `TODO` and `FIXME` in the code, what the user said in this session. Name the source of each. Something that already shipped is found in `git log` and the changelog, not guessed.
3. **Propose, as one numbered list:** move up, move back, merge, add, let go, shipped. One line each with the evidence. Something in Now for 60 days is split, moved back or dropped; it does not just stay.
4. **The user decides.** What matters most is theirs. You bring evidence and a recommendation, never a silent change of order. On their answer, edit the file, set `Reviewed` to today and run `check`.

**The first one:** do step 2 without a start date and propose the whole file. Take what is really there: five true items beat twenty invented ones. An idea of your own is allowed when it is marked `(proposed)` and has a reason from the project.

## The rest

- **`add <problem>`**: turn it into a problem if it came as a feature, keep the user's words, and look for the same problem in the file first, Not doing included: then say so instead of adding it. It goes to Later, or to Next when there is evidence. Never straight to Now.
- **`start <R#>`**: when Now is full, ask what leaves it. Write `done when` as something an outsider can check, set `since`, and offer `/brief` (or `/idea` when the solution is open), which takes over from here.
- **`ship <R#>`**: only when its `done when` is checked now and holds. Move it to Shipped in the words of the person who benefits, add it to the changelog under Unreleased, and name each place outside the repo that should hear of it. Drafting is yours, posting is the user's.
- **`drop <R#>: <reason>`**: to Not doing, with its id, the reason in their words and the date.

## Rules

- Ids are never reused: they are in commits and briefs.
- The repo may be public. No client names, prices agreed in private, security holes or personal data; those go to a private tracker, and the roadmap says "a security fix".
- One or two screens. When it grows, something is let go.
- Commit it like code, alone. Merging and publishing stay with the user.
