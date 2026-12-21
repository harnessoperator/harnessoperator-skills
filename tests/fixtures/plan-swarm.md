# Plan — plan-sandbox — 2026-12-20 23:40
- brief: plan-swarm-brief.md
- definition: plan-swarm-contract.md
- folder: /srv/plan-sandbox
- status: approved
- format: 2

## Goal
"Make the tip calculator split the bill between people and remember the last tip percentage."

## Premise check
- Premise: a visitor wants a per-person amount and does not want to retype the tip each visit.
- Counterexample: "remember" could mean across devices, which needs a backend; the brief rules that out, so same-browser memory is the reading.
- Cheaper way: a `?tip=15` link works but the visitor must build it; `localStorage` needs no action.
- Verdict: holds, with `localStorage`. In my words: three inputs (bill, tip %, people) give tip, total and per-person amount; the tip % survives a reload in the same browser.

## Current state
- The whole app is 4 lines in one file; the only logic is `go.onclick=()=>out.textContent=(bill.value*pct.value/100).toFixed(2)` — `index.html:4` (checked)
- It shows only the tip, to 2 decimals; no total, no people field — `index.html:2-4` (checked)
- An empty bill prints `0.00`, not `NaN`: `""*10/100` is `0` (inferred from JavaScript coercion, not run)
- No `<meta name=viewport>` and no CSS: a phone renders the page at desktop width — `index.html:1-4` (checked)
- No tests, no `package.json`, no build — `ls package.json test` found neither (checked)
- One git commit, `8941223 init`, clean tree — `git log --oneline` (checked)

## Baseline
- `command -v node && node --version` -> `/usr/local/bin/node`, v26.8.2, exit 0
- `ls package.json test` -> both missing, exit 1: no checks exist, so step 2.1 creates the first ones
- `git status --short` -> empty, exit 0
- `/opt/homebrew/bin/node --version` -> v22.23.2: a second node is installed, and `node --test test/` (directory form) fails there with "Cannot find module"; every test command in this plan names the file instead

## Assumptions
| id | assumption | verify by | cost | status |
|---|---|---|---|---|
| A1 | `localStorage` persists across a reload when the page is served from `http://localhost:8765` and read in the built-in browser | step 1 | S | open |
| A4 | the user accepts two new files, `calc.js` and `test/`, although the brief scopes the work to `index.html` only | ask the user at approval; default yes | S | open |
| A2 | `node --test` is available (Node 18 or later) | baseline: v26.8.2 | S | verified |
| A3 | Rounding the per-person share to 2 decimals is acceptable even when it does not sum exactly to the total | user's answer, default yes | S | open |

## Steps
### 1. Spike: does `localStorage` survive a reload on `http://localhost:8765`?
- What: find out before building whether the "remember" half of the goal works in the browser the plan will be checked in.
- For the AI: start `python3 -m http.server 8765` in `plan-sandbox/` (the browser pane cannot read `file://` pages), open `http://localhost:8765/index.html` in the built-in browser, run `localStorage.setItem('probe','1')` in the page console, reload, and read `localStorage.getItem('probe')`. If it fails, do not start step 4: record the result in History and ask the user whether a `?tip=` URL parameter (written with `history.replaceState`) is acceptable; the plan is then revised with them. Stop the server by its process id when done. Leave the server running for steps 3 to 6 if they follow at once.
- Why: C2 depends entirely on A1; if A1 is false, step 4 is a different design.
- Touches: none (read only; nothing in `plan-sandbox/` changes)
- Needs: tools: the built-in browser (`mcp__Claude_Browser__*`) · tools: `python3` 3.9 (stdlib `http.server`) · environment: port 8765 free · files: `plan-sandbox/index.html`
- Depends on: none
- Produces: a verified or refuted A1, written to the Assumptions table.
- Check: `localStorage.getItem('probe')` in the page console after a reload -> expect `"1"`; today: n/a, new
- Edge cases: private window -> `setItem` throws, so step 4 must catch it · storage disabled -> same
- If it fails: undo is nothing (read only); on a refuted A1 stop and ask the user whether a `?tip=` URL parameter is acceptable.
- Door: two-way
- Covers: none (spike for C2)
- Size: S
- Complexity: medium — a go/no-go probe whose result changes the plan
- Model: Opus 5.5 — judging a browser-reach failure needs care

### 2. Build the split as a pure function, tests first
- What: the arithmetic lives in `calc.js` with its own tests, so it can be checked without a browser.
- Why: C1 is arithmetic; testing it in isolation makes the pass/fail deterministic.
- Check: `node --test test/calc.test.js` -> expect 0 failures and at least 5 tests; today: no tests exist
- Door: two-way
- Covers: C1

#### 2.1 Write the failing tests
- What: `test/calc.test.js` states what `split(bill, pct, people)` must return, and fails because `calc.js` does not exist.
- For the AI: create `test/calc.test.js` using `node:test` and `node:assert`; import `{ split }` with `require('../calc.js')`. `split` returns `{ tip, total, perPerson }` as numbers rounded to 2 decimals, or `null` for an invalid bill. Write the cases from the Edge cases line and run them once to see them fail with a "cannot find module" error before writing any implementation.
- Why: a test that has never failed proves nothing; this makes step 2.2's pass meaningful.
- Touches: `test/calc.test.js` (write, new)
- Needs: tools: `node` 18 or later (found: v26.8.2) · environment: `plan-sandbox/` folder
- Depends on: none
- Produces: `test/calc.test.js`, failing for the right reason.
- Check: `node --test test/calc.test.js` -> expect failures mentioning `calc.js`; after 2.2: 0 failures; today: no `test/` folder
- Edge cases: 100/10/4 -> tip 10, total 110, perPerson 27.5 · 100/10/3 -> perPerson 36.67 · bill 0, -5 or NaN -> null · bill 0.005 -> null · people 0, NaN or -2 -> 1 · people 2.5 -> 2 · pct 0 -> tip 0 · pct NaN -> tip 0 · pct 100 -> total is double the bill · bill 1.005, pct 0, people 1 -> perPerson 1.01 · bill 0.3, pct 0 -> total 0.3. Every behaviour step 2.2 adds appears here as a test.
- If it fails: `rm -r test/`; stop after two failed attempts to get a module-not-found failure and ask.
- Door: two-way
- Covers: C1
- Size: S
- Complexity: low — writing tests from a given list of cases
- Model: Sonnet 5.5 — mechanical once the cases are listed

#### 2.2 Implement `calc.js`
- What: `split()` returns the amounts, so every test from 2.1 passes.
- For the AI: create `calc.js` exporting `split` for both worlds: `if (typeof module !== 'undefined') module.exports = { split }` and a global `split` for the browser, so one file serves the page and the tests. Coerce first, in this order: `b = Number(bill)`; return `null` when `!(b >= 0.01)` (this also catches NaN); `p = Math.floor(Number(people))` and `if (!(p >= 1)) p = 1` (`Math.max(1, NaN)` is NaN, so do not use it); `t = Number(pct)` and `if (!isFinite(t) || t < 0) t = 0`. Then `tip = b*t/100`, `total = b+tip`, `perPerson = total/p`, each rounded with `Math.round((x + Number.EPSILON)*100)/100` so 1.005 gives 1.01. Do not format strings here; display is step 3.
- Why: it is the arithmetic C1 checks; keeping it out of the page keeps step 3 about layout only.
- Touches: `calc.js` (write, new)
- Needs: tools: `node` · files: `test/calc.test.js`
- Depends on: 2.1
- Produces: `calc.js` with `split(bill, pct, people)`.
- Check: `node --test test/calc.test.js` -> expect 0 failures; today: failures from step 2.1
- Edge cases: 0.1+0.2 style floats (bill 0.3, pct 0) -> 0.3 not 0.30000000000000004 · people 2.5 -> clamp to a whole number via `Math.floor`, result for 2 · pct 100 -> total is double the bill
- If it fails: `rm calc.js`; stop after two failures on the same test and ask whether the expectation or the code is wrong.
- Door: two-way
- Covers: C1
- Size: S
- Complexity: medium — rounding and coercion order must be exact
- Model: Sonnet 5.5 — the tests from 2.1 catch any slip

### 3. Wire the page to `split()`
- What: a People input and three labelled results (tip, total, per person) driven by `calc.js`, with a hint for an invalid bill.
- For the AI: edit `index.html` only. Add `<script src="calc.js"></script>` before the inline script; add `<input id=people type=number min=1 value=1>` with `<label>` elements for all three inputs; replace the click handler body with a call to `split(Number(bill.value), Number(pct.value), Number(people.value))`; render `null` as `Enter a bill above 0`, otherwise three lines with `toFixed(2)`. Keep the page free of libraries. Replace `<p id=out>` with three elements `#out-tip`, `#out-total`, `#out-per`; the hint goes into `#out-tip` and the other two are cleared; write with `textContent`, never `innerHTML`, so a second press replaces and never appends. Labels read `Bill`, `Tip %`, `People`. Leave tip storage to step 4 and styling to step 5. When the check passes, commit only `index.html`, so a later undo cannot reach this step.
- Why: C1 is what a visitor sees; without this step the tested function is invisible.
- Touches: `index.html` (write, lines 1-4)
- Needs: tools: the built-in browser · files: `index.html`, `calc.js`
- Depends on: 2.2
- Produces: `index.html` showing tip, total and per person; ids `#out-tip`, `#out-total`, `#out-per`.
- Check: load `http://localhost:8765/index.html`, set bill 100, tip 10, people 4, press Calculate; read the `textContent` of `#out-tip`, `#out-total`, `#out-per` (each value in its own element, its label outside it) -> expect `10.00`, `110.00`, `27.50`; today: the three elements do not exist (`null`). look: browser console
- Edge cases: bill empty -> hint in `#out-tip`, no `NaN` anywhere · people 0 -> uses 1 · a second press replaces the values, never appends · bill 1e9 -> amounts in plain digits (display lives here, not in `calc.js`)
- If it fails: `git revert` this step's own commit; stop after two failures and ask.
- Door: two-way
- Covers: C1
- Size: M
- Complexity: medium — wiring a page to a function with edge states
- Model: Sonnet 5.5 — one file and a deterministic check

### 4. Remember the last tip percentage
- What: the tip % is saved on change and restored on load.
- For the AI: in `index.html` add an `input` event listener on `#pct` that writes `localStorage.setItem('tip', pct.value)`; on load read `tip` and set `#pct` when `Number(stored)` is finite and not negative; no upper limit, because the goal is to keep what the visitor chose, not to judge it. Wrap every storage call in `try/catch` so a blocked store never breaks step 3's calculation. Do not start this step if step 1 refuted A1; the plan is revised with the user first.
- Why: C2; the `try/catch` protects C1 when storage is refused.
- Touches: `index.html` (write, script block)
- Needs: tools: the built-in browser · files: `index.html`
- Depends on: 1, 3
- Produces: a persisted `tip` key; `#pct` restored on load.
- Check: run `localStorage.clear()`, then `pct.value='15'; pct.dispatchEvent(new Event('input'))` (a script assignment alone fires no event), reload, read `document.querySelector('#pct').value` -> expect `"15"`; today: `"10"` (the default). look: browser console
- Edge cases: stored value `abc` -> ignored, default 10 · stored 250 -> restored as 250 · stored -3 -> ignored · storage blocked -> page still calculates, tip not remembered
- If it fails: `git revert` this step's own commit; stop after two failures and ask.
- Door: two-way
- Covers: C2
- Size: S
- Complexity: medium — storage can throw and events must fire
- Model: Opus 5.5 — blocked storage must not break step 3

### 5. Fit a 360 px screen
- What: the page no longer scrolls sideways on a phone-width viewport.
- For the AI: in `index.html` add `<meta name=viewport content="width=device-width,initial-scale=1">` and a small `<style>` that stacks the labelled inputs in one column with `width:100%` and `box-sizing:border-box`. Avoid fixed pixel widths. Number inputs overflow when a label is long; test with the longest label.
- Why: C3; today there is no viewport meta and no CSS.
- Touches: `index.html` (write, head and style)
- Context: `index.html:1-4`
- Needs: tools: the built-in browser with a 360 px viewport (`resize_window` 360x740)
- Depends on: 3
- Produces: a mobile-safe layout.
- Check: at a 360 px emulated viewport, with bill 123456789, tip 10, people 3 calculated, run `!!document.querySelector('meta[name=viewport]') && window.innerWidth === 360 && document.documentElement.scrollWidth === document.documentElement.clientWidth` -> expect `true`; today: `false` (no viewport meta, so `innerWidth` reads about 980 and the width comparison alone would be vacuously true). look: browser console
- Edge cases: results with 9-digit amounts (the bill above) -> no sideways scroll · landscape 740 px -> still fits
- If it fails: `git revert` this step's own commit; stop after two failures and ask.
- Door: two-way
- Covers: C3
- Size: S
- Complexity: low — a meta tag and a small stylesheet
- Model: Sonnet 5.5 — one file, a measured check

### 6. Prove every criterion on the finished page
- What: run all three criterion checks once, after the last edit, and record the results.
- For the AI: after step 5 is done, run `node --test test/calc.test.js`, then load the page fresh, re-run the checks of steps 3, 4 and 5 in that order, and write the quoted results into the definition (through `done-contract.sh save`) as one line under each criterion: `  - evidence: <YYYY-MM-DD HH:MM> <short sha> — <quoted result>`; compare each timestamp with the last commit's time. Evidence from before the last edit does not count; if anything is edited here, repeat from the top.
- Why: the definition counts a criterion as met only with evidence from after the last edit.
- Touches: `plan-swarm-contract.md` (write, evidence lines only) · `index.html` (read)
- Needs: tools: the built-in browser · tools: `node` 18 or later
- Depends on: 4, 5
- Produces: evidence lines under C1, C2 and C3.
- Check: `node --test test/calc.test.js` -> expect 0 failures; today: no tests. Then the three browser checks -> expect all pass in one session, with `localStorage.clear()` first and a fresh tip value of 17 (not step 4's 15), so stale stored data cannot pass C2
- Edge cases: none: this step only measures
- If it fails: name the failing criterion and return to its step; never edit a criterion's text.
- Door: two-way
- Covers: C1, C2, C3
- Size: S
- Complexity: high — final evidence across all criteria, stale-data traps
- Model: Fable 5.2 — an independent judge of the whole result

## Coverage
| criterion | steps |
|---|---|
| C1 split result | 2, 2.1, 2.2, 3, 6 |
| C2 remembered tip | 1 (spike), 4, 6 |
| C3 360 px | 5, 6 |

Critical path: 2.1 -> 2.2 -> 3 -> 4 -> 6 (4 S + 1 M). Lane A (step 1) runs beside 2.1 and 2.2; step 4 waits for it.

## Pre-mortem
- A reload does nothing because `file://` storage is refused — signal: the probe in step 1 returns `null` — step: 1
- The tests pass because they never failed first (wrong import) — signal: step 2.1 shows no failure before `calc.js` exists — step: 2.1
- Float error shows `27.499999` or `1` instead of `27.50` or `1.01` — signal: the 100/10/3 or 1.005 test returns more or fewer than two decimals — step: 2.2
- A blocked store throws and breaks the whole calculator — signal: a console error on load in a private window — step: 4
- Evidence is gathered before the last edit and goes stale — signal: an evidence timestamp earlier than the last `index.html` change — step: 6
- A later step overwrites an earlier one's edit to `index.html` — signal: `git diff` shows a removed line from another step — step: 3

## Rejected
- `?tip=` in the URL as the main design: the visitor must build the link; kept only as the fallback if A1 is refuted.
- Cookies: no gain over `localStorage` and they are sent to a server that does not exist here.
- A test library such as Jest: a dependency for five assertions; `node:test` is built in.

## Out of scope
- Currencies, accounts, a backend.
- Tip presets and dark mode (nobody asked).

## History
- 2026-12-20 23:40 — drafted by /plan (format 2); checker, cold read and hostile review pending
