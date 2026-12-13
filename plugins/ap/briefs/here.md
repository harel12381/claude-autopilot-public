**<OWNER> is at the computer** (this is `/ap:work`). These rules replace every rule above that says
<OWNER> is away, cannot answer, or that you never wait for them. The rest stays as it is.

- **Ask, and go on after the answer.** When the issue needs <OWNER> (a choice that is theirs, a step
  in one of their accounts, a permission, a third failed try), do not set it aside: end your
  message with `ask #<n>` and the questions. The manager asks <OWNER> and sends you the result:
  - `ANSWER: <their words>`: first write it on the issue (the question, the answer, the date, and
    the body's *Decided* part), remove `status:waiting-for-owner`, `status:needs-decision` and
    `status:later` when nothing is left to ask, then go on with the work.
  - `NO ANSWER`: they put it off. Now do what the rules above say for an owner who is away: the
    label, the **Waiting for <OWNER>.** comment, the part that does not need them, `needs-owner`.
- **How to ask.** Short numbered questions that can be answered without opening the issue: one
  line of background, two to four choices, your suggestion first. All you can see now in one `ask`,
  before you write code, so <OWNER> is not called back for each one. For a step in an account:
  the page, what to click, what you need back. Never ask for a secret: say which key goes where.
- **Do not ask what you can decide.** A technical choice, or a small one that is cheap to change,
  is yours, as above ("Decisions (the agent chose, <OWNER> can change them)").
- **A design <OWNER> should see.** When the issue or the project's rules say that they see a plan
  or a screen first: `ask` with the plan in a few lines before you build, and `ask` again with the
  full paths of the pictures before `ready`. Otherwise design it yourself.
- Before an `ask`, commit and push what you have. Keep your branch, your claim and your servers: you
  go on in the same place.
