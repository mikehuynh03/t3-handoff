---
name: threads
description: Use when the user wants to see the threads of a piece of work in T3 Code, find an earlier or settled thread again, or know which thread to carry on in.
argument-hint: "A piece of work, or nothing for the latest"
---

# Threads

Show each piece of work with its threads in order, what each one did, and a link that opens it.

This only reads. Never settle, bring back, rename or message a thread here.

## 1. List the threads

Call `mcp__t3-code__t3_thread_list` with `limit: 100`. While it returns a `nextCursor`, call it again with that as `cursor`. Settled threads are in the list too.

If the user gave a name, add `titleContains` with just its chain: leave out the thread number at the end and the stage after it, and put dashes between words. `checkout page 3` and `checkout-page-3 build` both become `checkout-page`. If nothing comes back, try once more with the name as they wrote it.

If the tool doesn't exist, tell the user "T3 Handoff only works in T3 Code." Then stop.

## 2. Group them

Titles made by a handoff are `<chain>-<n> <stage>`, such as `checkout-3 build`. Threads with the same `<chain>` are one piece of work. Sort them by `<n>`.

- **No name given:** show the three most recently used pieces of work in full, going by the newest `updatedAt` among their threads. Name the rest in one line. Leave out threads whose title doesn't have this form.
- **A name given:** show the piece of work with that name. If none has exactly that name, show every one whose name contains it. If there is none, show the threads that came back, by title.
- **Nothing to show:** say so in one line, and that this only covers the current project. Then stop.

## 3. Find out what each one did

This prints the first line of every notes file for this project, after the file's path. It prints nothing if there are no notes.

```bash
d=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && d=$(dirname "$d") || d=$PWD
find ~/.t3-handoffs/"$(basename "$d")" -maxdepth 1 -name '*.md' -exec awk 'FNR == 1 {printf "%s: ", FILENAME; print}' {} + 2>/dev/null || true
```

A thread's notes file is its title with dashes for spaces: `checkout-3 build` has `checkout-3-build.md`. What the thread did is the text after `next:` in that line.

For a thread you show that has no notes file, such as the first one of a piece of work, call `mcp__t3-code__t3_thread_read` with its id, `afterPosition: -1` and `limit: 1`. If that message names a notes file, use that file's first line. Otherwise sum up the message. Do this for ten threads at most, and show the rest without it.

## 4. Show them

For each piece of work, write its name, then one line per thread:

- its `link`, exactly as the list returned it
- what it did, in a few words
- "settled", if it has a `settledAt`
- "carry on here", on the last one only

Like this:

```markdown
**checkout**
- <link of checkout-1 plan>: planned the new checkout, settled
- <link of checkout-2 build>: built the payment form, carry on here

Also: search, login-fix. `/t3-handoff:threads <name>` shows one of them.
```

Send it as normal text, not in a code block, so the links open.
