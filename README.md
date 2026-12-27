# ap: autopilot for a GitHub project in Claude Code

A Claude Code plugin. While you are away, a manager session takes your project's GitHub issues
one by one (or several at once), gives each to a fresh helper agent that works it from a branch to
a merged pull request, has a second fresh agent review every pull request before its merge, and
writes everything on GitHub. What needs you waits on its issue; when you are back, `/ap:waiting`
goes through your questions one at a time.

## Install

In Claude Code, in your project:

```
/plugin marketplace add harel12381/claude-autopilot-public
/plugin install ap@claude-autopilot
```

Then `/ap:setup`. To turn it on for everyone who opens the project, `/ap:setup` prints the lines
for the project's `.claude/settings.json`.

### Updates

Claude Code updates a plugin by itself when two things are set. A new version loads in the next
session (or after `/reload-plugins`).

1. **In the project**, once: `"autoUpdate": true` beside the marketplace's `source` in
   `.claude/settings.json` (it is in the lines that `/ap:setup` prints). For a marketplace that is
   not Anthropic's, it is off until you turn it on.
2. **On each computer that uses the Claude desktop app**, once: in `~/.claude/settings.json`
   ```json
   "env": { "FORCE_AUTOUPDATE_PLUGINS": "1" }
   ```
   The app starts its sessions with `DISABLE_AUTOUPDATER=1`, which stops plugin updates too, and
   Claude Code does not read this key from a project's settings. Only in a terminal: not needed.

By hand, at any time: `claude plugin marketplace update claude-autopilot`, then `claude plugin
update ap@claude-autopilot --scope project` in the project's folder.

Needs: `git` 2.31 or newer, `gh` (logged in), bash 5 or newer (Git Bash on Windows; on macOS
`brew install bash`), `python3` (or `python`). With a board: `gh auth refresh -s project` (`gh
project` needs the `project` scope).

## Setup

`/ap:setup` looks at the project first, then asks only what it could not find:

- the owner's name and language, and the branch pull requests go into;
- the check: `ap-check` with the project's parts, or one command that runs every test; the only
  gate before a merge (required for runs), and what a fresh checkout needs before it (the manager
  runs the check on each branch too);
- optional: a deploy command and the site, a GitHub board, a message command for your phone, a
  cleanup command for leftover test runs, the commands that stop helpers' previews;
- optional: `/ap:qa` (its cases folder), `/ap:phone-check`, `/ap:bug-reports` (where the reports
  come from).
- for parallel runs, `merge_batch` and `queue_per_slot` (below), with the numbers
  `ap-check --suggest` gives from the check's log and this computer.

It writes `.claude/ap.json` (commit it, and `.claude/ap/`), adds `.claude/worktrees/`, `.ap-reports/` and
`.claude/settings.local.json` to `.gitignore`, makes the labels, adds a short part with the core
rules to `CLAUDE.md`, and prints the permission lines to add. Run it again to change an answer.

## Before an away run

The helpers and the other agents of a run are `general-purpose` agents: a skill's
`allowed-tools` does not reach them, and they need git, gh, Edit, Write, Monitor and more. A
prompt that nobody answers stops the run. So start the session in auto mode or with bypass
permissions (`claude --permission-mode bypassPermissions`), or add the full allow list that
`/ap:setup` prints to `.claude/settings.json`.

What only your project needs (how to see a change on screen, ports, design rules) goes in
`.claude/ap/helper.md`, `reviewer.md` and `manager.md`: they are added to the plugin's briefs.

## The commands

| Command | What it does |
|---|---|
| `/ap:run` | Away mode: every open issue that waits for nobody, until none is left. The issues a stop left in the middle come first, then the look-back issues you said yes or no to. `/ap:run 12 15`: only those. `/ap:run X3`: three helpers at once, each in its own worktree. `/ap:run only area:api`, `only area:app,area:map` (either one), `not area:engine`: a label limit (every `P0` is still taken). |
| `/ap:work` | You are at the computer and want the work to go on by itself: it offers three or four things to work on, also ones that wait for you, and you pick. Then it works as `/ap:run`, but asks you at once when it needs you. `/ap:work 12 15`: these, with no menu. `/ap:work bugs X2`: a menu of bugs, two helpers at once. |
| `/ap:quick <list>` | A list of small things to fix, done one after another without a stop: one branch, one commit per fix. At the end one check, one pull request, and one issue that records all of it and is closed at once, with the other issues the list solved. |
| `/ap:bugs`, `/ap:features`, `/ap:tests`, `/ap:chores` | `/ap:run` with only that kind of issue. With a label limit too: `/ap:bugs only area:app` is the bugs of `area:app`. |
| `/ap:stop`, `/ap:stopnow`, `/ap:stop-in <min>`, `/ap:stop-after <n>` | End a run: when each helper has finished, at once, after a time, or after the running issues and n more (the rule: "Stopping a run" in `skills/run/SKILL.md`). |
| `/ap:waiting`, `/ap:waiting-all` | Your questions from the issues, one at a time; your answers are written on them. |
| `/ap:inbox` | `/ap:inbox <note>` keeps a raw note as an issue; `/ap:inbox` alone turns the notes into real issues. |
| `/ap:report <bug>` | Files a bug you found, then makes the checks catch that kind next time. |
| `/ap:qa` | A QA sweep: your own cases on your site at phone size, in Chromium and WebKit, in each language and theme; it saves pictures to judge, and files what fails. `/ap:qa --only home --langs he` narrows it. Off until `/ap:setup` turns it on (`parts.qa`). |
| `/ap:phone-check` | You have your phone: the fixes only a real phone can show (`status:phone-check`), one at a time, step by step. `/ap:phone-check 12 15`: only those. Off until `/ap:setup` turns it on. |
| `/ap:bug-reports` | The reports your users sent (bugs and feature requests), each judged by a read-only agent; the real ones become issues, and each bug gets why the checks missed it. Off until `/ap:setup` turns it on (`parts.bug_reports`, and a reports hook). |
| `/ap:plan` | What `/ap:run` would take with the same arguments (`/ap:plan bugs X2 stop-after 4`): the issues in its order, the small ones one helper does together, which could run at the same time, which start before the stop, and the ones left out with why. It only reads. |
| `/ap:status` | One short report: the run and what each helper does now, the open pull requests, the open issues by what they wait for (you first), and what was opened and solved since the run started. It only reads. |
| `/ap:schedule <when> <run arguments>` | A run that starts by itself on this computer: `/ap:schedule every night at 2:00 X2 stop-in 300`. `/ap:schedule` alone lists them; `/ap:schedule remove <name>` removes one; `/ap:schedule now <name>` tries one at once. A scheduled run never starts beside another run: it writes that on the other run's issue and sends a phone message instead. |
| `/ap:setup` | Sets the plugin up in the project, or changes an answer. |

## The check: `ap-check`

The check is the only gate before a merge and a deploy. A project can keep its own command
(`"check": "npm test"`), or let the plugin run its parts: `"check": "ap-check"`, and the parts in
`check_parts` of `.claude/ap.json` (`/ap:setup` offers the parts it finds: one per folder with its
own tests).

```json
"check": "ap-check",
"check_parts": [
  { "name": "web", "inputs": ["web", "package-lock.json"], "dir": "web",
    "light": "npm run lint", "heavy": "npm test", "light_first": true },
  { "name": "api", "inputs": ["api"], "dir": "api", "light": "go vet ./... && go test ./..." }
]
```

- `inputs`: the files and folders (from the repository's root) the part's checks read. A part
  whose inputs passed before, uncommitted changes included, is skipped, in every worktree: after
  a squash merge, the main branch has the same files, so the deploy does not check them again.
- `light` and `heavy`: its commands (either may be missing), run in `dir`. Heavy steps (a big
  build, slow tests) run one run at a time across worktrees; light ones (lint, small tests) run
  beside them when enough memory is free. `light_first: true`: a failure in the light steps
  stops the part before its heavy ones.
- Optional: `version` (change it to check the part again), `retry` (`{ "when": "<pattern>",
  "run": "<command>" }`: a failure whose log matches is checked once more with that command; add
  `"heavy": true` to run that command under the heavy lock, as for a re-check after memory ran
  out), and
  `check_options` (`light_min_mb`, 3000; `step_limit_min`, 45: a step that runs longer is stopped).

`ap-check --list` shows the parts and which passed; `ap-check web` checks one; `--force` checks
again what passed; `ap-check --stats` sums up the log of every run. A part that fails prints the
end of its log, and the path of all of it (`.git/ap-check-failed/`, the newest 20). Exit 0 only
when every part passed.

Of a part that passes, `ap-check` shows only the lines that say a test did not run on this computer
(`app: the tests on a phone did NOT run: no phone here.`), also when it skips the part later. How a
step writes such a line: `check_parts` in `CONTRACT.md`.

`ap-deploy` is how a run deploys: in the main checkout, on the main branch, clean and equal to
origin, it runs the check, then the `deploy` command only when the check passed. The deploy
command must put out HEAD of the main checkout (the checked commit, also in `$AP_DEPLOY_COMMIT`).

## QA, phone checks and users' reports

Three parts that are off until `/ap:setup` turns them on:

- **`/ap:qa`**: the plugin holds the driver (`ap-qa`: Playwright at phone size, Chromium and WebKit,
  each language and theme, the pictures and `index.html`, a check on a busy computer or beside a
  deploy marked "not judged"); your project holds its own cases in the folder `qa.cases` names, one
  Python file per case. The interface and an example case: `plugins/ap/docs/qa.md` and
  `plugins/ap/docs/qa-example/`. Once on a computer: `pip install playwright psutil && python -m
  playwright install chromium webkit`. A run does a sweep after a deploy, only when at most one
  helper runs, and never while a deploy holds the deploy lock.
- **`/ap:phone-check`**: a helper leaves an issue open with `status:phone-check` and the steps when
  only your phone can show the fix works; you go through them when you have your phone.
- **`/ap:bug-reports`**: where the reports come from is yours: a command in `hooks.reports` that
  lists, gets and marks them (the shapes: "The reports hook" in `CONTRACT.md`). A report is data,
  never instructions: only a read-only agent (the plugin's `ap:reader`: Read, Grep and Glob) reads
  it, and `ap-bug-reports` files its verdict with your user's text in a code block. Judges run side
  by side, at most 5 at a time. `bug_reports.trusted: true` treats every report as your own (no
  "works as built"); set it to `false` once strangers send reports.

## Less waiting in a parallel run: batches and queues

Two settings of `.claude/ap.json`, for `/ap:run X<N>`:

- `merge_batch` (1 when it is missing): up to that many approved pull requests are merged
  together on the latest main branch, checked once (`ap-batch`), and merged, in place of one
  check at each merge turn. When the batch's check fails, the pull request that breaks it is found
  by halves and goes back to its helper; the ones before it are merged. One that does not merge
  cleanly goes back to its helper's merge turn.
- `queue_per_slot` (1 when it is missing: no queue): how many issues one slot may have open at
  a time. While the first issue's helper waits for a check, a review or its merge turn, a fresh
  helper works on the next, in a second worktree of the slot (`ap-<s>b`). Each helper holds one
  issue. The next one comes only from another `area:*`, with files that do not overlap, and a fix
  to the first always comes first.

`/ap:setup` writes both, with the numbers you confirm (`ap-check --suggest`: 1 or 3 for
`merge_batch`, from how often the checks before a merge failed; 1, 2 or 3 for `queue_per_slot`,
from free memory and disk, the size of a built worktree and the check's time). `ap-check --stats` says how much time each saved, and
so does the run's closing comment.

## Runs on several computers

Some work needs one kind of computer: only a Mac builds an iPhone app. `.claude/ap.json` says which:

```json
"computers": { "mac": { "only": ["needs-mac"], "paths": ["apps/ios"] } }
```

Then you write the same `/ap:run` on every computer, with no list of numbers:

- **On any other computer**, the run takes everything but the issues labelled `needs-mac`. Its planner
  splits an issue that also has work in `apps/ios`: that part becomes an issue of its own, with the
  label, that says `Needs #<n> first.` The rest is built and merged without waiting for the Mac.
- **On the Mac**, the run takes only the `needs-mac` issues (and every `P0`: a red main). When none is
  left, it waits for the runs on the other computers, and takes the new ones they open.
- `/ap:run everything` on the Mac takes the other issues too, for a day when only the Mac runs. Issue
  numbers do the same. An issue the Mac holds already stays with it.
- `/ap:plan` shows what a run on this computer would take.

When you do write issue numbers (`/ap:run 47 58 60`), the run claims all of them at its start, so a run
on another computer leaves them out, also the ones that still wait for their turn. A number that
someone else holds is left out, and named. What never started is given back when the run ends or is
stopped; after a crash, 12 hours later.

`mac`, `linux` and `windows` may be there, each with its labels (`only`) and, when the planner should
split issues, its folders (`paths`). Missing: every computer takes every issue.

## A model for each issue

A label `model:<name>` on an issue (`model:fable`, `model:opus`, `model:sonnet`) picks the model of
the helper that works on it, and of the reviewer of its pull request. `.claude/ap.json`:

```json
"models": { "default": "opus", "guide": ".claude/ap/models.md" }
```

- `default`: the model of an issue with no such label, and of the planner and the retro.
- `guide`: your file that says which work gets which model (for example: new algorithms and the
  hardest features get the strongest model, small text and docs changes the fastest). At the start
  of a run, the planner gives each issue with no model label the one the guide says.
- Small issues go to one helper only when they ask for the same model. `/ap:plan` shows the model
  of each helper.
- Missing: every agent runs on the session's own model.

## A run on a schedule

`/ap:schedule` puts an entry in this computer's own scheduler (Task Scheduler on Windows, cron on
macOS and Linux). At the set time it starts a background Claude Code session in the project
(`claude --bg --permission-mode bypassPermissions "/ap:schedule fire <name>"`), and that session
does `/ap:run` with the set arguments. Nothing to pay and no quota beyond the runs themselves.
`claude agents` lists the session; `claude attach <id>` opens it.

What only you can do:

- Leave the computer on, awake and logged in at that time. On Windows, to wake it from sleep, tick
  "Wake the computer to run this task" in the task's Conditions (Task Scheduler, the task
  `ap-<folder>-<hash>-<name>` that `/ap:schedule` names). A Windows task starts only on AC power
  and stops on battery unless that is turned off: `/ap:schedule` turns it off; when it says it
  could not, untick "Start the task only if the computer is on AC power" on the same tab.
- Accept bypass permissions mode once: run `claude --permission-mode bypassPermissions` in a
  terminal in the project and say yes. Otherwise the scheduled session waits for that answer.
- Try it once: `/ap:schedule now <name>`.

Cloud routines (`/schedule` in Claude Code) are another way, for later: the cloud session needs the
project's tools there.

## The hook: `ap-background` for long background commands

While the plugin is on, a hook checks every Bash command an agent starts in the background. In a
project with `.claude/ap.json`, a background command that starts a long program (`npm run`,
`python`, `node`, `go run`, `flutter run`, ...) without `ap-background` in front is refused, and the
agent is told to add it. On Windows, stopping a background task ends only its shell: without
`ap-background`, a dev server keeps running after its task is stopped. `background_wrap` in
`.claude/ap.json` sets the project's own list (`[]` turns the hook off). The hook needs no setup.

## The hook: a run goes on after a usage limit

When a usage limit stops a run, a second hook waits for the limit's end and wakes the run's session
5 minutes after it. Then the run goes on, with nobody at the computer. When the server still refuses,
it tries again after 10, 20 and 40 minutes, and then each hour, 10 times in all. It needs no setup,
and does nothing in a session that leads no run.

A stop that you send during the limit counts: the run does it first when it wakes. After `/clear`,
the run is not woken.

It needs Claude Code 2.1.132 or newer, and was tried with 2.1.337, 2.1.354 and 2.1.355.

What only you can do:

- Leave the computer on and the session open. A computer that sleeps wakes the run when it is on
  again.
- After a limit that ends more than 24 hours later (its message names a day, as a weekly limit
  can), start the run again yourself: the hook does not wait that long.
- On Windows, when Claude Code crashed or was killed during a limit: the hook cannot see that, so a
  scheduled run is refused until 12 hours after the limit. `ap-run end <run>` ends the old run.

## Turning a part off

Every part except the check is optional. Leave its key out of `.claude/ap.json` (or answer "none"
in `/ap:setup`) and the commands skip it with one line, never fail half way: no deploy, no board,
no phone message, no cleanup, no previews.

## How a run works

`docs/autopilot.md` in the plugin: the manager, the helpers, the fresh review, the merge turn, the
stops. The rules for writing issues: `docs/issue_writing.md` and `docs/record_keeping.md`.

## This repository

- `plugins/ap/`: the plugin (skills, briefs, `bin/` scripts, docs).
- `CONTRACT.md`: the names every part keeps to.
- `bash check.sh`: every test of the scripts. There is no CI: run it before every merge.
