# T3 Handoff

**Automatic handoffs for long Claude threads in [T3 Code](https://t3.codes).** When a thread gets long, this Claude Code plugin writes down where the work stands and carries on in a fresh thread by itself. If you prefer, it asks you first.

<img src="docs/demo.gif" width="960" alt="A short clip in four steps. The plugin is installed with two commands. A thread in T3 Code grows past 300K tokens while Claude builds a checkout. Claude writes notes by itself, with what is done, a decision and the next step. A fresh thread starts by itself, reads the notes and builds the payment page, and the old thread moves to Settled.">

<sub>This clip is drawn, not recorded, and T3 Code doesn't show the length bar. The handoff is automatic once you've answered <a href="#set-up">four short questions</a>, one time.</sub>

Long threads cost more and get less reliable, because every turn reads everything before it again.

## What it does

![A long thread is written down as notes, and a fresh thread carries on from them.](docs/how-it-works.svg)

- **Notices a long thread.** At 300K tokens of context, Claude finishes its current task and then carries on in a fresh thread, or asks you first if you prefer that. If little work is left, it finishes in the same thread. Ask for something new in a long thread and the same happens: the current task is finished first, and your request goes along. Questions and feedback are answered where you are.
- **Writes the state down.** Uncommitted files, decisions, what was checked, what failed and the next step go into `~/.t3-handoffs/<project>/`. Claude also copies any files the next thread needs from temporary folders into `~/.t3-handoffs`.
- **Starts the next thread.** It opens in the same project or worktree, with a numbered title such as `checkout-3 build`, and reads those notes first. If the current thread has no numbered title, Claude gives it one too.
- **Keeps track of your threads.** The old thread leaves your list once its work has moved, and `/t3-handoff:threads` finds it again. See [When the old thread settles](#when-the-old-thread-settles).
- **Says what it did.** Each handoff tells you why it happened, which model the new thread got and where the notes are.

The new thread is told not to push, merge or deploy without your yes. That is an instruction to Claude, not a lock.

It only works in Claude threads, not Codex or other agents. A helper that another thread started gets no reminder, because it has to report back to that thread. In a terminal or another app, reminders stay off.

## When the old thread settles

Settling takes a thread off your list. Nothing is deleted. With session tracking on, the old thread settles when all of these are true:

- **The handoff worked.** The notes are written and the next thread has started.
- **Nothing is still running in it**, such as a subagent or a background command.
- **It isn't waiting on you** to answer something it asked after the handoff.
- **You aren't keeping it.** It stays if it's pinned, snoozed or watching a pull request, or if you ask Claude to keep it.

Usually that is right after the handoff. If something is still running, the old thread stays and checks again each time it finishes a turn. A message from you brings it back, and it settles again after Claude answers.

If the new thread takes the work over and you had set a `/goal` in the old one, the handoff pauses it there, so the old thread doesn't keep going. The goal is written in the notes, but only you can set it: type it again in the new thread if you want it to run there.

It also stays if the next thread works beside it instead of taking over. Claude does these checks by following instructions, so if a thread is ever left behind, you can settle it yourself. To turn session tracking off, use `/t3-handoff:settings`.

## Install

You need T3 Code, Claude Code and `jq`, which macOS 15 and later already has. Run this in a terminal:

```sh
claude plugin marketplace add mikehuynh03/t3-handoff
claude plugin install t3-handoff@t3-handoff
```

To use it in one project only, run both commands in that project's folder with `--scope local`.

## Set up

Open a new Claude thread in T3 Code and send any message. Before it starts, Claude asks four questions:

| Question | Choices |
|---|---|
| When a thread gets long, what should happen? | **Start it by itself**, ask me first, or only when I ask |
| How long is long? | **300K tokens**, 150K or 450K. On a model with a 200K context, 120K, 80K or 150K |
| Which model should the new thread use? | **Match the task**, or the same as this thread |
| Keep track of your threads after a handoff? | **On**, or off. When it's off, old threads stay on the list until you settle them |

The bold ones are recommended. You can also type your own number of tokens or a model name. Nothing hands off until you've answered. In Plan mode your answers may not be saved, so use a normal thread for this.

A thread must also have grown by at least 50K tokens since it started before a reminder comes, so new threads don't hand off right away.

If you skip the questions, Claude saves "Only when I ask", which turns reminders off, and leaves session tracking on. If you stop Claude at the questions, the next new thread asks again.

## Use

| Command | What it does |
|---|---|
| `/t3-handoff:handoff` | Hands off now. You can add what the next thread should do, such as `/t3-handoff:handoff review the checkout changes` |
| `/t3-handoff:threads` | Lists each piece of work in this project with its threads in order, what each one did and a link that opens it. Settled threads are listed too. Add a name to see only that work, such as `/t3-handoff:threads checkout` |
| `/t3-handoff:settings` | Shows your choices and changes them |

To keep one thread going, tell Claude not to hand off.

Your choices are in `~/.t3-handoffs/settings.json` and apply to every project.

## Update

```sh
claude plugin marketplace update t3-handoff
claude plugin update t3-handoff@t3-handoff
```

If you're coming from 0.2.1 or earlier, session tracking is off, so your old threads stay on the list. You can turn it on, and off again, with `/t3-handoff:settings`.

## Remove

```sh
claude plugin uninstall t3-handoff@t3-handoff
claude plugin marketplace remove t3-handoff
```

If you installed with `--scope local`, add that to the first command and run it in the same folder.

Your notes and choices stay in `~/.t3-handoffs`. Delete that folder to remove them too.

## Test

```sh
bash tests/test-context-reminder.sh
bash tests/test-pause-goal.sh
bash tests/test-settings.sh
```
