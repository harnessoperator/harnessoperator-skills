# Plan — demo — 2026-01-01 10:00
- brief: none
- definition: plan-contract.md
- folder: /srv/demo
- status: draft
- format: 2

## Goal
"Show a greeting"

## Premise check
Holds.

## Current state
- The page is empty — `index.html:1` (checked)

## Baseline
- `ls test` -> missing, exit 1

## Assumptions
| id | assumption | verify by | cost | status |
|---|---|---|---|---|
| A1 | the page is served as UTF-8 | step 1 | S | open |

## Steps
### 1. Print the greeting
- What: the page shows the text Hello.
- For the AI: edit index.html only, put the single line Hello inside the body element, keep the title element as it is, and do not add scripts, styles or other files to the project.
- Why: C1 is this text.
- Touches: `index.html` (write)
- Needs: files: `index.html` · tools: `grep`
- Depends on: none
- Produces: `index.html` containing Hello.
- Check: `grep -c Hello index.html` -> expect 1; today: 0
- Edge cases: none: a static line
- If it fails: `git checkout index.html`; stop after two failures and ask.
- Door: two-way
- Covers: C1
- Size: S
- Complexity: low — one line, no judgment needed
- Model: Sonnet 5.5 — a mechanical edit the check fully verifies

## Coverage
| criterion | steps |
|---|---|
| C1 | 1 |

## Pre-mortem
- The file is saved in the wrong encoding — signal: garbled text in the browser — step: 1
- Another edit removes the line — signal: grep returns 0 — step: 1
- The check passes on a comment — signal: Hello only inside an HTML comment — step: 1
- The wrong file is edited — signal: git diff shows another path — step: 1
- A cached page hides the change — signal: the browser shows the old text — step: 1

## Rejected
- A template engine: one line does not need it.

## Out of scope
- Styling.

## History
- 2026-01-01 10:00 — drafted by /plan
