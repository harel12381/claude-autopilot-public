---
name: work
description: Automatic work while the owner is at the computer - offer a few things to work on, also ones that wait for the owner, let them pick, then take the picks to merged pull requests and ask as questions come up
allowed-tools: Bash(gh:*), Bash(git:*), Bash(ap-git-sync:*), Bash(ap-run:*), Bash(ap-list:*), Bash(ap-wait-list:*), Bash(ap-claim:*), Bash(ap-brief:*), Bash(ap-notify:*), Bash(ap-config:*), Bash(ap-check-branch:*), Bash(ap-check:*), Bash(ap-batch:*), Bash(ap-deploy:*), Bash(ap-background:*), Bash(ap-qa:*), Bash(ap-bug-reports:*), Read, Write, Agent, SendMessage, TaskStop, AskUserQuestion
---

# /ap:work

Arguments: `$ARGUMENTS`

The owner is here, and wants the work to go on by itself. This is `/ap:run` with two differences:
the owner picks what to work on, and a question gets its answer now, in this chat, so an issue that
waits for the owner can be worked on too. You are the **manager**, as in `/ap:run`: you pick, ask,
start helpers and keep their short reports; you write no code.

Read `${CLAUDE_PLUGIN_ROOT}/skills/run/SKILL.md` first. Its rules hold here, except what this file
changes. Start with its part "0. The project's settings" (no `.claude/ap.json`, or no `check`: say
what it says, and stop). Running this command is the owner's approval to start helper agents, for
this session only.

## 1. The menu

**Show it at once:** nothing else runs before it (no check, no cleanup, no run issue).

| Arguments | What to do |
|---|---|
| empty | The menu, from every open issue. |
| a kind or a label limit (`bugs`, `only area:app`, `not size:L`) | The menu, only from those. |
| issue numbers (`47 58`) | No menu: these are the picks. |
| `X<N>`, a stop (`stop-in 60`) | As in `/ap:run`. They go with all of the above. |

```bash
ap-list --json [the label limit]
```

`order` is what an agent can do alone. `left_out` says why each other issue is left out. Of those,
offer also the ones that wait for the owner or that they put off (`waits for the owner`, `later`):
they are here now. Not the ones that are blocked, in progress, in an open pull request, on a branch
or held by someone else; an issue that waits for a phone check belongs to `/ap:phone-check`.
`cut` names a list of GitHub that was cut, so issues are missing: say so in one line above the menu.

Make **three or four options**, and ask with one AskUserQuestion, `multiSelect: true`:

- An option is one issue, or a few small ones that belong together. Its label says what the owner
  gets, in a few words of their language, not the issue's title. Its description: the numbers, the
  size, why now, and what you need from them ("two questions first", "nothing").
- The first option is your suggestion, marked "(Recommended)": `P0` first, then what sets the most
  other work free.
- When issues wait for the owner, at least one option is such an issue. Read the last **Waiting for
  <owner>.** comment of the ones you offer (`gh issue view <N> --comments`), not of all of them.
- Different kinds of work, when there are: not four bugs of one screen.

The owner can write something else ("Other"): issue numbers, a kind of work (a new menu), or a new
task. A new task gets an issue first (`${CLAUDE_PLUGIN_ROOT}/docs/issue_writing.md`; search for one
that has it already), and is a pick.

## 2. The questions first

For each pick that waits for the owner, ask its questions now, before any helper: the part "2. One
issue at a time" of `${CLAUDE_PLUGIN_ROOT}/skills/waiting/SKILL.md`, and write each answer down as
the part "3. Write it down at once" of `${CLAUDE_PLUGIN_ROOT}/skills/waiting/SKILL.md` says (the
issue, then its labels). Then nobody is called back for what was known from the start. A pick they
put off here leaves the list.

A pick whose whole work is the owner's (a step in an account, a thing to look at together) is done
here with them, as a "do" issue, while the helpers work on the others.

## 3. The work

The steps of `/ap:run`, with the picks as its list, and these changes:

| In `/ap:run` | Here |
|---|---|
| "1. Before the first helper" | The same. |
| "2. The list" | `ap-list --run <run id> <the picks>`: a named issue is taken also when it waits. |
| "3. The run issue" | The same, titled `[autopilot] Work of <YYYY-MM-DD>`, with the picks in its body. |
| "3a. New reports from users", "3b. The planner" | Not done. A helper says `needs #<M>` itself; say so to the owner, and put `#<M>` before it. |
| The helper's brief | `ap-brief helper --here ...`: it tells the helper that the owner is here. |
| "4. One issue at a time", "4b", "4c", "4d" | The same: the fresh review and the check before every merge too. |
| `ap-notify` | Not used: say it in the chat. |
| "Never stop to ask the owner something" | Ask (below). |
| The deploys | When the picks are merged, and when the owner wants to see something live. |

**A helper reports `ask #<N>`** with its questions. This is a report with a result word: do not send
it back to work. Ask the owner at once: closed choices with AskUserQuestion, its suggestion first;
pictures it names, shown in the chat. Then send the same helper (SendMessage) `ANSWER: <the owner's
words>`, or `NO ANSWER` when they put it off. Its questions count for no round and no failure.
Never answer for the owner.

**Keep the owner informed in one line each:** what started, what was merged, what is live. They can
write at any time: a new pick joins the list, a change of mind goes to its helper, "what now?" gets
two or three lines. Their stops work as in "Stopping a run".

**"I am going away"** (or no wish to be asked any more): every open question gets `NO ANSWER`,
and so does each `ask` that a running helper still sends. The later helpers get their brief without
`--here`, and `ap-notify` is on again. The rest is `/ap:run`
on the picks that are left. Ask once, before they go, whether it should go on with the whole list
after them.

## 4. The next menu, or the end

When the picks are done (merged, put off or failed): deploy, when the project deploys. Say in a few
short lines what was done, then show a fresh menu (step 1), with one option that ends the session.

The end: the part "6. The end of the run" of `${CLAUDE_PLUGIN_ROOT}/skills/run/SKILL.md`, without
the look back and without the message to the phone.
