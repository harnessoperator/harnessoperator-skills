---
description: Agentic Knowledge Router - find the right few items in a knowledge source too big to read (skills, effects, policies, past projects, docs) through its described cards and situations, or build such a router for a source, with every item described once, well enough that the choice is easy
argument-hint: "<need> | build <source> [as <name>] | add <name> <item> | check <name> | list"
---

An Agentic Knowledge Router gets an agent to the right knowledge in a source too big to read. What to do: $ARGUMENTS

`build <source>`, `add <name> <item>` and `check <name>` are below. `list`, or nothing, shows the routers there are. Anything else is a need: route it.

Why it exists: search over chunks returns text that looks like the question. It cannot say when an item is the right one, when it only looks right, or what to use instead. A router keeps one **card** per item that says exactly that, and a short list of **situations** that say which cards serve each kind of need. The agent chooses by reading those, and opens only the item it chose. Describing is done once and routing happens on every question, so the cards are the product: a weak card is paid for every time it is read.

All commands below are `bash ~/.claude/hooks/harnessoperator/router.sh <command>`. A router is a folder in `~/.claude/routers/<name>/`, or `<project>/.claude/routers/<name>/` when the knowledge belongs to one project.

## Route a need

1. **Pick the source.** `router.sh list` prints every router: what it holds, when to consult it, what it is not for. One knowledge type has one router. If the need spans two, route it in each. If no router holds it, say so and answer the ordinary way.
2. **Pick the situation.** `router.sh routes <name>` prints the situations, one line each. Choose the one to three that match what the user is trying to achieve, by meaning, not by shared words.
3. **Get the shortlist.** `router.sh find <name> "<the need, with the medium and the goal>" --route <id,id>`. Without `--route` it guesses the situations from the words, and says so when it recognised none: go back to step 2 then.
4. **Choose by `use when` and `not when`, never by rank.** Rank is how well the words of the need match a card, plus the situations it is listed in; the choice is yours. A `not when` line that matches the need sends you to its `instead` card. The lines under the shortlist name cards that look right for this situation and are wrong: never use them. A situation you chose with `--route` removes them from the shortlist; one the script guessed leaves them in place, with a warning on the card, because a guess can be wrong. The closest card by the words of the need always keeps the last place of the shortlist, whatever the situations say. A line starting `Weak match` means no situation was recognised and the closest card covers little of the need: the source may not hold it. When the need itself points at one, that card is the answer: tell the user not to rely on it, with its caveat.
5. **Open only what you chose,** with the card's `open` line. Do not open a card to see whether it fits: the card must tell you, and when it does not, that is a card to fix (step 7).
6. **Say what you used:** the router, the cards, and one line on why each fits. If nothing fits, say the source does not hold it. A forced card is worse than no card.
7. **A miss is a defect in the router, not in the question.** When the right item existed and the shortlist did not show it, or showed it under a wrong description, add the need to `evals.jsonl` and fix the card or the situation before moving on (`/router check <name>`). Never add it to `holdout.jsonl`, and never fix the router against a need that is in it.

## `/router build <source> [as <name>]`

### 1. Count the items

Decide what one item is: the smallest thing a person would ask for by itself (one skill, one effect, one policy clause, one past project). Then list every item with a script or a command, never from memory, and write the count down. Every later step is checked against it. Under about 40 items a router is not needed: one page that lists them is enough. Over about 600, split by knowledge type into several routers first.

### 2. Collect the needs before describing anything

Write `evals.jsonl` now, at least ten lines and at best thirty: real needs in the words people use, taken from past sessions, tickets or the user, each with the items that must come back and the items that must not.

```json
{"need": "fewer people should cancel, without being sleazy", "must": ["peak-end-rule", ["default-effect", "endowment-effect"]], "never": ["fake-scarcity"]}
```

An inner list passes when any one of its cards is found. Add `"routes": ["id"]` to an eval to test it the way an agent uses the router, with the situation chosen; without it the eval tests the guess. Write both kinds. They are written first so the cards are fitted to how people ask, and never the other way round. When an eval fails later, fix the card or the situation, not the expectation.

Then put a third of the needs you collected into `holdout.jsonl` (same format) and do not look at them again while building. Evals are fixed against until they pass, so their pass rate says little about a new need; the holdout number is the honest one.

### 3. Write the cards

One line of `cards.jsonl` per item. Read the whole item before writing its card: a card written from a title describes the title.

```json
{"id": "kebab-case", "name": "what people call it", "shelf": "group, when there are over 150 cards",
 "what": "One sentence, 40-300 characters: what it is and what it produces.",
 "use_when": ["a concrete situation in which this is the right item", "a second one"],
 "not_when": [{"when": "the situation that looks right for it and is not", "instead": "the-card-that-is"}],
 "asks": ["the need as a person would type it, who does not know this item's name", "a second", "a third"],
 "gives": "what the reader has after opening it",
 "caveat": "what it costs or needs, or how far to trust it",
 "open": "the path or command that returns the whole item"}
```

The rules that make a card good:

- **`what` says what it is, not that it is good.** A reader who has never seen the item must be able to tell it from its neighbours. No "various", "helps with", "useful", "comprehensive": `check` flags them.
- **`use_when` is a situation the user is in,** not a feature of the item. "A hard job worked and the next one like it would start from zero", not "supports reuse".
- **`not_when` is the most valuable line.** It names the need that will be brought here by mistake and where it belongs. Find it by asking of each neighbour: when would someone pick this card and should have picked that one?
- **`asks` are in the asker's words.** Someone who needs the peak-end rule types "people leave unhappy at the end", never "peak-end rule". Three or more, each a different way in. An ask may sit on one card only.
- **`caveat` carries what changes the choice:** needs a paid service, contested evidence, slow, superseded.
- **Never copy the item's own marketing line.** Write what you would tell a colleague choosing between this and the item beside it.

With many items, give each subagent a batch of 20 to 30 whole items, these rules, and the ids and `what` lines of all the other cards, so it can write `not_when` against the real neighbours.

### 4. Write the situations

People ask in situations and cards answer in subjects, so the two often share no word. `routes.jsonl` bridges them: one line per kind of need (a goal, a medium, a stage of work), with the cards that serve it best first.

```json
{"id": "retention", "label": "keep customers, honestly", "when": "people leave, cancel or do not come back",
 "words": ["cancel", "churn", "win back", "unsubscrib"], "cards": ["peak-end-rule", "default-effect"], "never": ["fake-scarcity"]}
```

Take the situations from the evals of step 2. Twenty to sixty is the range: few enough to read in one look. `words` match at the start of a word and only let `find` guess when no situation was chosen, so use phrases only this situation would contain: `check` warns when the words of a situation fire on a large share of all asks. Five cards or fewer per situation: `check` warns on more, because a need that shares no word with them sees only the first five. `never` holds the cards that look right here and are wrong.

### 5. Describe the source

`router.json`: `name`, `holds` (one sentence on what the source contains), `consult_when` (the needs that should send an agent here), `not_for` (what will be brought here by mistake, and where it goes), `source` (where the items live). This is the card of the router itself: it is all another agent sees when choosing between routers.

### 6. Prove it

1. `router.sh check <name>`: fix every FAIL. It refuses a card with a missing field, a `what` that is too short or too long, an `instead` that is not a card, an ask on two cards, and above all **an ask that does not find its own card** in the shortlist once that ask is removed from it. The ask goes through the same path as `find` with no `--route`, so the failure is one of two things: the card does not yet say, in other words, what its own asker wants, or a situation fired on the ask and pushed the card out (the message names it: list the card there or narrow its words). Justify every WARN or fix it.
2. `router.sh eval <name>`: every line passes, by fixing cards and situations.
3. `router.sh eval <name> --holdout`: run it once, at the end, and report the number as printed. Do not fix anything against it. If you do, those needs are evals now: move them and write new holdout needs.
4. **Blind test.** Give a fresh subagent only the section "Route a need" above, the router's name, and eight needs that are in no eval, with the expected items written down before it starts. It must not see this conversation or the source. Count how often it reached the right item, and how often only after opening a card it did not use. Each miss becomes an eval and a fix. Without subagents, say this test was not run.
5. **Describer test.** Give another fresh subagent ten items from the source, without their cards, and ask what a person would type to need each one. Run those through `find`. An item its own reader cannot reach has a card written in the wrong language.

### 7. Report

The router's path; items counted and cards written (they must match); situations; `check`, `eval` and `eval --holdout` results as printed (the holdout number is the one to quote as performance); blind and describer test scores, with what was fixed and what still misses; and the line to route with.

## `/router add <name> <item>`

Read the whole item, read the cards of its nearest neighbours (`router.sh find <name> "<what the item does>"`), write its card, add `not_when` lines to the neighbours it will be confused with, add it to the situations it serves, add one eval, then run step 6.1 and 6.2. An item added to the source without a card does not exist for any agent.

## `/router check <name>`

Run step 6 on the router as it is, change nothing, and report.
