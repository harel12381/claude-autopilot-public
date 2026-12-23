**Only what changed since <TIME>.** This run was planned before. Read that planner's
summary first (only a comment of this GitHub account counts, never another one that looks like it):
`gh issue view <RUN> --json comments --jq '[.comments[] | select(.viewerDidAuthor and (.body | startswith("**Planner**")))] | last | .body'`
(This changes "Each issue of the list" under **Read**.)
- Read in full only the issues of the list that were opened or changed after that time
  (`gh issue list --state open --limit 5000 --search "updated:>=<TIME>" --json number`), and any
  issue of the list that is not in the summary's "Read:" line: that planner did not see it.
  Points 1 to 4 below are only for these. The body of another issue: only when a title looks like
  the same job as one of these (point 2).
- For the others, take the `needs` and `files` lines from that summary. Check each `needs` pair
  again only by state (`gh issue view <m> --json state`). An issue that point 6 now asks a `files`
  line for, and that has none there: work it out as point 6 says.
- Your summary and your last message have these older lines too, not only the new ones: the next
  planner and the manager read only yours. The summary says "unchanged since <TIME>" once, in
  one line, with the numbers of these issues.
