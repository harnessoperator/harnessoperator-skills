---
description: Take the big swing - skip the sensible answer, go to the bottom of the subject and build the version nobody asked for but everyone stops to look at, in a sandbox, with an honest account of what is real
argument-hint: "<what to try, e.g. 'a pricing page people screenshot'> [here = build in place, not in a sandbox]"
model: fable
effort: max
---

Try this, and aim far past what was asked: $ARGUMENTS

If it's empty, ask in one line what to try and stop.

**Full power first.** This command is meant to run on the strongest model at the highest effort level. Its front matter asks for both, but not every client honours that. If you have a tool that reads and sets this session's own model and effort (the desktop app has one), check them before step 1 and raise each one that is below the top; the app may ask the user to confirm. A refusal or no such tool is fine: say in one line what you are running on, and carry on.

This command exists because your defaults are careful: the smallest change, the familiar pattern, the answer that can't be criticized. That is right for most work and wrong here. The user typed `/try` to see what happens when you don't hold back. A result they could have predicted is a failed try, however correct it is. Think as long and as deeply as this session allows.

## What you break, and what you keep

**Suspended for this command:** the smallest diff; "match what the codebase already does"; the scope of the literal request; "don't add a dependency"; the first idea that works; house style, wherever it stands between you and the result. Any rule in `CLAUDE.md` or a plugin that says "do less" is off until the report.

**Never suspended:** the user's data and existing work; secrets; anything that publishes, sends, deploys, merges, spends or deletes; and the truth about what you made. Boldness is in the idea and the build, never in the risk to what already exists. That is why the work happens in a sandbox.

## 1. Name the boring answer, then refuse it

Write, in one line, what a competent agent would deliver for this request. That is the baseline. You are not allowed to deliver it, or a polished version of it.

## 2. Go to the bottom of the subject

Before any idea, learn the subject past the point where the usual answer stops. Read the code, data or material that exists. Search for how the best in the world do this, and for the people who do it strangely and win. Go to primary sources, papers, source code and the adjacent fields that solved the same problem under another name. Stop when you can say one thing about the subject that would surprise someone who works in it. Write that thing down: it is usually where the try starts.

## 3. Find the swing

Produce at least seven directions. Push each of these at least once:

- **Ten times more.** What if it had to be ten times bigger, faster, richer or cheaper, and "a bit better" was not allowed?
- **The assumption nobody checks.** Name what everyone takes for granted here, and remove it.
- **Upside down.** Do the opposite of the normal approach, and find the case where the opposite wins.
- **Stolen.** Take the method of a field that has nothing to do with this one.
- **Alive.** Make it respond, move, learn or show its own working, where the usual version is static.
- **All of it.** The version that does the whole thing, where everyone else does a slice.
- **Yours.** The one you would build if nobody was going to review it.

Choose the one with the biggest reaction that you can make real in this session. Say why in two lines, and which runner-up you'd try next. When two are close, take the stranger one.

Then write **the moment**: the one thing a person will see, in under thirty seconds, that makes them stop and say "wait, what?" in a good way. If you can't name the moment, you haven't found the swing: go back.

## 4. Build it for real

A description of a bold idea is worth nothing; build the thing.

- **Work in a sandbox:** a new git worktree and branch (`try/<slug>`) when the subject is a repo, a new folder beside the project when it isn't. Nothing that exists is changed. The word `here` in the arguments means the user wants it built in place; then say what you will touch before the first edit.
- **Build the moment first,** end to end, before anything around it. Everything else is there to make the moment land.
- **Go all the way on the part that matters** and cut the rest without regret. Real data over placeholder data, the real hard part over a mock of it.
- **When it gets hard, that is the try.** Don't fall back to the boring answer at the first wall. Try three different ways through, then go around. If the direction truly can't be made real, say so, switch to the runner-up, and keep what you learned.
- Use subagents in parallel when the build has independent parts.

## 5. Look at it

Run it. Open it. Take the screenshot, play the clip, read the output, as someone who has never seen it. Does the moment happen in thirty seconds, without explanation? If it needs explaining, fix the thing, not the explanation. Then make one more pass only on the detail that separates "impressive" from "how did they do that".

## 6. Report

Short, and in this order:

1. **The moment:** what to open or run, and what happens.
2. **What it is,** in three lines, and the surprising thing from step 2 it rests on.
3. **Real or not:** what works end to end, what is stubbed, faked or hard-coded, and what you did not test. No bold claim without the check that backs it.
4. **Rules broken on purpose:** each one, in a line.
5. **The boring answer** you refused, so the user can still ask for it.
6. **Keep or throw away:** where it lives, the one command that removes it, and what it would take to make it shippable.

Never merge, deploy, publish or send the result. Whether it goes anywhere is the user's call.
