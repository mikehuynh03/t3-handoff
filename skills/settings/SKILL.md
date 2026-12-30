---
name: settings
description: Use when T3 Handoff has just been installed and isn't set up yet, or when the user wants to see or change when threads hand off, whether they are asked first, which model the next thread gets, or whether session tracking is on.
argument-hint: "What to change, or nothing to see the choices"
---

# T3 Handoff settings

Start with this. It prints the user's choices, or exits with 3 if the setup hasn't been done.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/settings.sh" show
```

If `show` exits with 4, tell the user "T3 Handoff only works in T3 Code." Then stop.

## Not set up yet

1. Send this text as it is:

   > **T3 Handoff is on.** When a thread gets long, Claude saves notes and carries on in a fresh one, because long threads cost more and get less reliable. Nothing happens until you've answered four quick questions.

2. Ask all four in one AskUserQuestion call, with these words and in this order.

   **When a thread gets long, what should happen?** (header: `New thread`)

   | Option | Description | Saves |
   |---|---|---|
   | Start it by itself (Recommended) | A new thread opens and carries on without asking | `start=auto` |
   | Ask me first | Claude says why and waits for your answer | `start=ask` |
   | Only when I ask | No reminders. You type /t3-handoff:handoff | `start=manual` |

   **How long is long?** (header: `Length`)

   | Option | Description | Saves |
   |---|---|---|
   | Normal (Recommended) | 300K tokens, or 120K on a model with a 200K context | `length=normal` |
   | Early | 150K tokens, or 80K. Hands off more often | `length=early` |
   | Late | 450K tokens, or 150K. Hands off less often | `length=late` |

   **Which model should the new thread use?** (header: `Model`)

   | Option | Description | Saves |
   |---|---|---|
   | Match the task (Recommended) | Sonnet for small fixes, Opus for bigger work | `model=match` |
   | Same as this thread | Keeps the model and effort you're using | `model=same` |

   **Keep track of your threads after a handoff?** (header: `Tracking`)

   | Option | Description | Saves |
   |---|---|---|
   | On (Recommended) | The old thread leaves the list, and /t3-handoff:threads finds it again | `tracking=on` |
   | Off | Old threads stay on the list until you settle them | `tracking=off` |

   An answer in their own words works too: `length` takes a number of tokens, such as `length=200000` (on a model with a 200K context it counts as at most 150K), and `model` takes a name, such as `model=opus`.

3. Save the answers in one call:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/settings.sh" set start=auto length=normal model=match tracking=on
   ```

   If saving is blocked, as it can be in Plan mode, say the choices weren't saved and that `/t3-handoff:settings` works in a thread outside Plan mode.

   If they skip the questions, save `start=manual tracking=on` and tell them "Only when I ask" turns reminders off and session tracking is on. If they skip only the one about tracking, save `tracking=on` with their answers and say so. If they stop Claude at the questions, save nothing so the next new thread asks again.

4. Show what the script printed, and say they can change it any time with `/t3-handoff:settings`.
5. If they asked for a handoff and skipped the questions, tell them you didn't hand off and stop. Otherwise, do what they asked before setup.

## Already set up

If they said what to change, save just that with `set` and show the result.

Otherwise show the choices, then ask what to change with AskUserQuestion, using the options from the tables above with the current one marked `(now)` in place of `(Recommended)`. Save only what changed.

Someone who set this up before 0.2.2 has session tracking off until they turn it on.

A thread must also have grown by at least 50K tokens since it started before a reminder comes. Say so if they pick a low number.

The choices apply to every project. A change counts from the next reminder on, in open threads too.
