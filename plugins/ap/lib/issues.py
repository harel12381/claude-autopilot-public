# What ap-list and ap-status share about the open issues: how the facts are read, the labels a
# run leaves out, the label limit, which issues a stop left in the middle and which look-back
# issues the owner approved, who holds which issue (the claims of ap-claim), which issues need
# another kind of computer (`computers`), and the run's list itself (run_list). Only functions and names: the
# script's own file is added after this one (`python -I -c "<this file><its file>"`).
import json
import re
import sys

# The labels that keep an issue out of the run's list (step 2 of skills/run/SKILL.md).
LEAVE_OUT = ("status:waiting-for-owner", "status:needs-decision", "status:blocked", "status:later",
             "status:in-progress", "status:phone-check", "type:decision", "tracking", "inbox")
STOPPED = "**Stopped in the middle.**"
DECIDED = "**Decided**"


def parts(text):
    """The facts: {name: [the text of each part with that name]}. A part starts with "@@ <name>"."""
    out, name, lines = {}, None, []
    for line in text.splitlines():
        if line.startswith("@@ "):
            if name is not None:
                out.setdefault(name, []).append("\n".join(lines))
            name, lines = line[3:].strip(), []
        else:
            lines.append(line)
    if name is not None:
        out.setdefault(name, []).append("\n".join(lines))
    return out


def read_facts():
    return parts(sys.stdin.buffer.read().decode("utf-8", "replace"))


def cut_lists(facts):
    """The lists of GitHub that may have been cut, {name: where it stops, in words} (lib/facts.sh)."""
    return dict(text.split("\t", 1) for text in facts.get("cut", []))


def cut_text(facts):
    """Those lists, each as one line: "issues: the list stops at 5000, ..."."""
    return ["%s: %s" % item for item in cut_lists(facts).items()]


def one(facts, name, default=""):
    return facts.get(name, [default])[0]


def json_part(facts, name, default):
    text = one(facts, name).strip()
    return json.loads(text) if text else default


def labels(issue):
    return [lab["name"] for lab in issue.get("labels") or []]


def priority(issue):
    for name in labels(issue):
        if re.fullmatch(r"P[0-3]", name):
            return name
    return None


def order(issue):
    return (priority(issue) or "P9", issue["number"])


def label_limit(args):
    """The label limit from the arguments: every `--label a,b` is needed (either of its labels),
    and no `--not c` may be there. {"all": [["a", "b"]], "not": ["c"]}."""
    limit = {"all": [], "not": []}
    for flag, value in zip(args, args[1:]):
        if flag == "--label":
            limit["all"].append([x.strip() for x in value.split(",") if x.strip()])
        elif flag == "--not":
            limit["not"].append(value.strip())
    return limit


def limit_text(limit):
    """The limit in a few words ("type:bug, area:app or area:map, not size:L"), or "" for none."""
    words = [" or ".join(group) for group in limit["all"]]
    words += ["not " + name for name in limit["not"]]
    return ", ".join(words)


def keeps(issue, limit):
    """The label limit keeps the issue: every P0 is kept, whatever its labels."""
    names = labels(issue)
    if priority(issue) == "P0":
        return True
    if any(not any(x in names for x in group) for group in limit["all"]):
        return False
    return not any(x in names for x in limit["not"])


def bodies(issue):
    return [(c.get("body") or "").strip() for c in issue.get("comments") or []]


def stopped_numbers(in_progress):
    """The issues a stop left in the middle: their last comment starts with **Stopped in the middle.**"""
    return {i["number"] for i in in_progress if (bodies(i) or [""])[-1].startswith(STOPPED)}


def approved_lookbacks(lookbacks):
    """The look-back issues the owner said yes or no to: a comment starts with **Decided**."""
    return {i["number"] for i in lookbacks if any(b.startswith(DECIDED) for b in bodies(i))}


def is_lookback(issue, approved):
    return issue["number"] in approved and issue.get("title", "").startswith("[retro]")


def lookback_keeps(issue, limit):
    """An approved look-back issue changes the run itself: a kind or --label limit never leaves it
    out, only a --not that names one of its labels."""
    return not any(x in labels(issue) for x in limit["not"])


BRANCH_ISSUE = re.compile(r"^[^/]+/(\d+)-")
# Why a label of LEAVE_OUT keeps an issue out, in the plan's words; a tracking issue is not named.
HOLD_WHY = {"status:waiting-for-owner": "waits for the owner", "status:needs-decision": "waits for the owner",
            "type:decision": "waits for the owner", "status:phone-check": "waits for a phone check",
            "status:blocked": "blocked", "status:in-progress": "in progress", "status:later": "later",
            "inbox": "an inbox note", "tracking": None}


def branch_issue(branch):
    """The issue a branch is named for (`fix/47-slug`: 47), or None."""
    m = BRANCH_ISSUE.match(branch or "")
    return int(m.group(1)) if m else None


def hold_why(names, leave_out):
    """Why a label keeps the issue out ("" for a tracking issue), or None when none does."""
    for x in names:
        if x in LEAVE_OUT + leave_out:
            return HOLD_WHY.get(x, "has " + x) or ""
    return None


def open_branches(facts):
    """The branches on origin that may hold work: all but the ones whose last commit is the head of
    a merged pull request. The part "branches" has a branch per line, its last commit after a tab."""
    merged = {(p.get("headRefName"), p.get("headRefOid")) for p in json_part(facts, "merged_heads", [])}
    out = []
    for line in one(facts, "branches").splitlines():
        name, _, commit = line.strip().partition("\t")
        if name and (name, commit) not in merged:
            out.append(name)
    return out


def taken_elsewhere(facts):
    """{issue: why}: the issues another session may be on, an open pull request ("open PR #M") or
    a branch on origin that is not merged ("branch <name>") named for them."""
    out = {}
    for branch in open_branches(facts):
        n = branch_issue(branch)
        if n is not None:
            out.setdefault(n, "branch " + branch)
    for p in json_part(facts, "prs", []):
        n = branch_issue(p.get("headRefName"))
        if n is not None:
            out[n] = "open PR #%d" % p["number"]
    return out


def claims(facts):
    """{issue: claim}: the claims of ap-claim list --tsv, each {"user", "computer", "since",
    "run", "mine", "queued"} (queued: it waits for its turn in that run)."""
    out = {}
    for line in one(facts, "claims").splitlines():
        f = line.split("\t")
        if len(f) >= 7 and f[0].isdigit():
            out[int(f[0])] = {"user": f[2], "computer": f[3], "since": f[4], "run": f[5], "mine": f[6] == "1",
                              "queued": len(f) >= 8 and f[7] != ""}
    return out


def claim_who(c):
    """"dana on dana-pc since 2026-12-11 10:00 UTC", and ", waiting in its run" for a queued one."""
    since = c["since"].replace("T", " ")[:16]
    return "%s on %s since %s UTC%s" % (c["user"], c["computer"], since, ", waiting in its run" if c["queued"] else "")


def held_elsewhere(facts):
    """{issue: why}: the issues someone else holds (another person, or this one on another computer),
    and the ones that wait in another run that goes on on this computer."""
    others = one(facts, "others").split()
    return {n: "held by " + claim_who(c) for n, c in claims(facts).items()
            if not c["mine"] or (c["queued"] and c["run"] in others)}


def computers(facts):
    """(this computer's system, {system: its labels}) from the setting `computers`: the issues with
    one of these labels need a computer of that system, and a run there takes only those."""
    out = {}
    setting = json_part(facts, "computers", {})
    if not isinstance(setting, dict):
        raise ValueError(".claude/ap.json: computers must be an object")
    for system, conf in setting.items():
        only = conf.get("only") if isinstance(conf, dict) else None
        if system not in ("mac", "linux", "windows") or not isinstance(only, list) or not only or \
                not all(isinstance(x, str) and x for x in only):
            raise ValueError('.claude/ap.json: computers takes mac, linux or windows, each with '
                             '"only": [labels] (see %r)' % system)
        out[system] = only
    return one(facts, "computer").strip(), out


def needs_other(issue, system, by_system):
    """Why this computer cannot do the issue ("needs a mac"), or None when it can."""
    names = labels(issue)
    if any(x in names for x in by_system.get(system, [])):
        return None
    other = [s for s, only in by_system.items() if s != system and any(x in names for x in only)]
    return "needs a %s computer, this one is %s" % (" or ".join(other), system) if other else None


def left_to_others(issue, system, by_system):
    """Why a run on this computer leaves the issue to the others, or None: a computer with labels of
    its own takes only the issues with one of them, and every P0."""
    only = by_system.get(system, [])
    if not only or priority(issue) == "P0" or any(x in labels(issue) for x in only):
        return None
    return "any computer can do it, and a %s takes only %s" % (system, " or ".join(only))


def run_list(facts, limit, leave_out, numbers, everything=False):
    """The run's list, in the one place it is built (ap-list prints it, /ap:plan and /ap:status
    show it). (taken, left, quiet): the issues the run takes in order, each with its mark; the
    ones left out that the list says, as (number, issue or None, why); and the ones a label, the
    label limit or the kind of computer leaves out, which only the plan names, as (number, issue,
    why). `everything`: a computer with labels of its own takes the other issues too."""
    issues = {i["number"]: i for i in json_part(facts, "issues", [])}
    in_progress = {i["number"]: i for i in json_part(facts, "in_progress", [])}
    stopped = stopped_numbers(in_progress.values())
    approved = approved_lookbacks(json_part(facts, "lookback", []))
    elsewhere = taken_elsewhere(facts)
    claimed, held = claims(facts), held_elsewhere(facts)
    others = " ".join(one(facts, "others").split())
    system, by_system = computers(facts)
    taken, left, quiet = [], [], []

    if numbers:  # only those, in that order: a named issue is taken even when it is in progress,
        # but never while someone else holds it
        gone = "not in the list, which was cut" if "issues" in cut_lists(facts) else "not open"
        for n in numbers:
            issue = issues.get(n)
            if issue is None:
                left.append((n, None, gone))
            elif n in held:
                left.append((n, issue, held[n] + " (take it on purpose: ap-claim take --force %d)" % n))
            elif needs_other(issue, system, by_system):
                left.append((n, issue, needs_other(issue, system, by_system)))
            elif not keeps(issue, limit):
                left.append((n, issue, "not in the label limit"))
            else:
                taken.append((issue, hold_why(labels(issue), leave_out) or ""))
        return taken, left, quiet

    first, lookback, rest = [], [], []
    for issue in sorted(issues.values(), key=order):
        n, names = issue["number"], labels(issue)
        # In progress is looked at after the other labels: whoever works on it, they keep it out.
        why = hold_why([x for x in names if x != "status:in-progress"], leave_out)
        if why is None:
            why = needs_other(issue, system, by_system)
        # An issue that this computer holds stays with it: no other computer takes it.
        if why is None and not everything and not claimed.get(n, {}).get("mine"):
            why = left_to_others(issue, system, by_system)
        if why is not None:
            if why:
                quiet.append((n, issue, why))
        elif n in stopped:
            if n in held:
                left.append((n, issue, "stopped in the middle, " + held[n]))
            elif others:
                left.append((n, issue, "stopped in the middle, but another run goes on: %s" % others))
            elif not keeps(issue, limit):
                left.append((n, issue, "stopped in the middle, not in the label limit"))
            else:
                first.append((issue, "stopped in the middle"))
        elif "status:in-progress" in names:
            why = HOLD_WHY["status:in-progress"]
            if n in in_progress and n not in claimed:
                left.append((n, issue, "%s, but nobody holds it; last change %s" % (why, in_progress[n]["updatedAt"][:10])))
            else:
                quiet.append((n, issue, why))
        elif is_lookback(issue, approved) and not lookback_keeps(issue, limit):
            quiet.append((n, issue, "not in the label limit"))
        elif not is_lookback(issue, approved) and not keeps(issue, limit):
            quiet.append((n, issue, "not in the label limit"))
        elif n in held:
            left.append((n, issue, held[n]))
        elif n in elsewhere:
            left.append((n, issue, elsewhere[n]))
        elif is_lookback(issue, approved):
            lookback.append((issue, "approved look back"))
        else:
            rest.append((issue, ""))
    return first + lookback + rest, left, quiet
