---
name: quick
description: A list of small fixes, done one after another without a stop - one branch, one commit per fix; at the end of the list one check, one pull request, and one issue that records everything and is closed at once (/ap:quick <the list>)
allowed-tools: Bash(gh:*), Bash(git:*), Bash(ap-git-sync:*), Bash(ap-config:*), Bash(ap-claim:*), Bash(ap-run:*), Bash(ap-check:*), Bash(ap-deploy:*), Bash(ap-background:*), Read, Grep, Glob, Edit, Write, AskUserQuestion
---

# /ap:quick

Arguments: `$ARGUMENTS` (the owner's list, in any form and language; screenshots may be in the chat)

The owner gives a list of small things to fix. Do them one after another, yourself, in this
session. **Nothing is written on GitHub between two fixes but the commits:** no issue, no comment,
no label, no pull request. At the end of the list, one issue records all of it.

Running this command is the owner's approval for that, for this list: it comes before a rule of the
project that says every task has an issue before it starts, or that each fix has its own pull
request. Every other rule of the project holds (its code, texts, design and tests).

**First:** read `.claude/ap.json`: `repo`, `owner`, `chat_language` (talk to the owner in it),
`main_branch` ("main" below), `check`, `board` and `deploy` (missing: no such step). No
`.claude/ap.json`, or no `check`: say in one line that `/ap:setup` must run first, and stop. No list
in the arguments: ask for it in one line, and stop; their next message is the list.

## 1. Start

- **One branch, in a worktree of its own**, so other sessions keep their files:
  ```bash
  ap-git-sync fetch && git worktree add -b fix/quick-<YYYYMMDD-HHMM> <folder> origin/<main>
  ```
  `<folder>`: where the project's `CLAUDE.md` says worktrees go; else
  `<main checkout>/.claude/worktrees/quick-<YYYYMMDD-HHMM>`. Run `hooks.check_setup` in it when it
  is set. Do all the work there. Never `git stash`: all worktrees share one stash list.
- Put every point of the list in your task list, in its order. Do not ask the owner to confirm it.
- A point that names an issue (`#47`): `ap-claim take 47`. Someone else holds it: leave the point
  out, and say so at the end.

## 2. One fix after another

For each point: find the cause, fix it there, add or change the test that holds it, run only the
tests near it (and look at the screen, when it shows there). Then commit and push, and go on:

```bash
git add <its files> && git commit -F <file> && ap-git-sync push
```

**The commit is the record until the end**, so a session that is cut off loses nothing. First line:
what is fixed. Body: what was wrong, the cause, what changed, what tests it. One commit per point.

Between two points: no full check, no review, no deploy, no summary. One short line in the chat per
fix at most.

- **The owner adds a point** while you work: it goes at the end of the list. A correction to a fix
  you made comes first.
- **A question** only the owner can answer: keep it, go on with the next point, and ask all the kept
  questions together after the last one. Choose small things yourself.
- **Not a quick fix** (a new design, saved data, several parts of the product, or a cause that three
  tries did not fix): undo what you began of it, and leave it for step 3.5.
- **Found on the way**, not on the list: small and beside the fix, do it. Else leave it for step 3.5.

## 3. The end of the list

When every point is done or left out, or the owner says to stop (finish the point you are on):

1. **The kept questions**, all in one AskUserQuestion. Do what the answers allow.
2. **One review, one check:** `git merge origin/<main>` after `ap-git-sync fetch`. Run
   `/code-review` and `/simplify` on the branch's diff against `origin/<main>`, fix every real
   finding, commit. Then the project's check, in this worktree (in the background when it takes
   long). It fails: fix the cause, and run it again. Never merge without it.
3. **The issue.** First find the open issues this list solved:
   ```bash
   gh issue list --state open --limit 5000 --json number,title --jq '.[] | "#\(.number) \(.title)"'
   ```
   Read each one that a fix may touch, with its comments (`gh issue view <N>`, then with
   `--comments`). Solved: every line of its "When is it done" holds now. Then open the one issue, in
   simple English (`${CLAUDE_PLUGIN_ROOT}/docs/issue_writing.md`):
   - Title: `Quick fixes, <YYYY-MM-DD>: <what they are about, in a few words>`.
   - Body: a numbered list, one point per fix: the problem, the cause, what changed, what tests it,
     its commit. Then **Also solves** (the issues found above) and **Left out** (the points not
     done, and why).
   - Labels: `type:bug` when most are bugs, else `type:chore`; a priority, a `size:*`, and the
     `area:*` of most fixes. On the board, when there is one.
4. **The merge.** A pull request into main, with the review's findings, and a `Closes #<N>` line for
   the new issue and for each solved one. Then, in the foreground:
   ```bash
   ap-git-sync push && ap-git-sync merge <PR>
   ```
   `ap-git-sync merge` (and `ap-check`, exit 3) refuses a branch that is behind main: then
   `ap-git-sync fetch && git merge origin/<main_branch>`, run the check again, push, and merge.
   Then close each one by hand: `gh issue comment <N> --body-file <file> && gh issue close <N>`
   (GitHub may have closed it already: write the comment all the same).
   - The new issue: `Fixed in #<PR>.`, and what was not tested.
   - A solved issue: its own comment, not a copy: what solved it, the cause, what tests it, and
     `Fixed in #<PR>, with the list of #<the new issue>.` Remove its waiting and progress labels.
   - Solved in part: a comment with what is done and what is left; it stays open.
   - Held by someone else (`ap-claim list`): a comment only; its holder closes it.
   - `ap-claim release` the ones you claimed.
5. **What was left out.** Each point not done, and each thing found on the way, gets an issue of its
   own, open (search first; an open one that has it gets a comment). A question with no answer:
   `status:waiting-for-owner`, and a comment that starts with **Waiting for <owner>.**
6. **The deploy**, when the project deploys: in the main checkout, on main:
   `ap-git-sync pull && ap-deploy`. A run that goes on (`ap-run list`) deploys by itself: leave it to
   that run. The main checkout is on another branch or not clean: do not touch it, and say that the
   deploy is left.
7. Remove the worktree (`git worktree remove <folder>`). The branch stays.

**The reply**, short, in the `chat_language`: one line per point (done, or left out and why), the
other issues that were closed, and whether it is live. Last line: `Recorded: #<the new issue>, ...`.

The next list is a new `/ap:quick`: a new branch, and a new issue.
