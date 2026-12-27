#!/usr/bin/env bash
# Tests ap-brief in a throwaway repository with a .claude/ap.json:
#   - each of the four briefs is written to <common .git>/ap-autopilot/briefs/, with no <WORD>
#     left, except the words the agent fills in itself (<PR> in the helper's, <M> in the retro's);
#   - every path it fills in has only / (bash, which the agents use, drops a \);
#   - the values come from the settings and the command line: repo, owner, main branch, check,
#     the run, the issues (with and without #), the pull request;
#   - the project's own part comes after the plugin's brief, under its line;
#   - with a board, the <BOARD> line names it; without one, the line is gone; the same for the
#     planner's <MODELS> line and models.guide (a file of the project), and for its <COMPUTERS> step
#     and the kinds of `computers` that have paths and are not this computer's;
#   - a planner with --since gets the part that reads only what changed since then, with the time and
#     the run in it; without it, it does not; a value that is no date, and any other brief, is an error;
#   - a helper of a parallel run gets its slot and worktree lines, --older-than 90 on its cleanup,
#     and the note last;
#   - with --here (the owner is at the computer) a helper gets briefs/here.md, filled in, after the
#     project's part; without it, it does not; no other brief takes --here;
#   - a word it cannot fill (a reviewer with no --pr, no check set) is an error, and no file is
#     written; an unknown brief or option is an error.
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILED=0
fail() { echo "brief-test: $*" >&2; FAILED=1; }
M=$T/main
g init -q -b trunk "$M" || exit 1
mkdir -p "$M/.claude/ap"
echo "- Run the tests with make." >"$M/.claude/ap/helper.md"
CONFIG='"repo": "o/n", "owner": "Ada", "main_branch": "trunk", "check": "make check", "briefs": { "helper": ".claude/ap/helper.md" }, "hooks": { "cleanup": "bash clean.sh" }'
write_config "$M" "{ $CONFIG }"
B=$M/.git/ap-autopilot/briefs
run() { (cd "$M" && ap-brief "$@" >"$T/out" 2>"$T/err"); }
left() { # file, words allowed: fails when another <WORD> is left in it
  local w
  w=$(grep -o '<[A-Z][A-Z_]*>' "$1" | sort -u | grep -vxF -f <(printf '%s\n' "${@:2}") | paste -sd' ' -)
  [ -z "$w" ] || fail "${1##*/} still has $w"
}

run helper --run 11 --n "#7"; rc=$?
f=$B/helper-11-7.md
[ $rc = 0 ] && [ -f "$f" ] || fail "helper: exit $rc, no $f ($(cat "$T/err"))"
[ "$(cat "$T/out")" -ef "$f" ] || [[ $(cat "$T/out") == *ap-autopilot/briefs/helper-11-7.md ]] || fail "helper: it printed $(cat "$T/out")"
left "$f" '<PR>'
grep -q 'o/n' "$f" && grep -q 'Ada' "$f" && grep -q 'make check' "$f" && grep -q '#7' "$f" ||
  fail "helper: a value is missing (repo, owner, check or issue)"
grep -q 'trunk' "$f" || fail "helper: the main branch is not filled in"
grep -q 'gh project item-add' "$f" && fail "helper: a board line, with no board set"
grep -q 'bash clean.sh`' "$f" || fail "helper: the cleanup is not filled in"
grep -q '[/\\]docs' "$f" || fail "helper: the docs folder is not filled in"
grep -q '\\docs\|\\ap-autopilot' "$f" && fail "helper: a path with a \\: $(grep -m1 '\\docs\|\\ap-autopilot' "$f")"
n=$(grep -n "^\*\*This project's own rules\*\*" "$f" | cut -d: -f1)
[ -n "$n" ] && grep -q 'Run the tests with make' < <(tail -n +"$n" "$f") || fail "helper: the project's part is not after its line"

write_config "$M" "{ $CONFIG, \"board\": { \"number\": 4, \"owner\": \"ada\" } }"
run helper --run 11 --n 8 --slot 2 --worktree ap-2b --note "Only the README."; rc=$?
f=$B/helper-11-8.md
[ $rc = 0 ] || fail "a parallel helper: exit $rc ($(cat "$T/err"))"
grep -q 'gh project item-add 4 --owner ada' "$f" || fail "the board is not named"
grep -qx 'Your slot is 2.' "$f" && grep -qx 'Your worktree is ap-2b.' "$f" || fail "no slot or worktree line"
grep -q 'bash clean.sh --older-than 90`' "$f" || fail "a parallel helper's cleanup has no --older-than 90"
[ "$(tail -1 "$f")" = "Only the README." ] || fail "the note is not the last line"
run helper --run 11 --n 9 --note "Keep <THIS> word."; rc=$?
[ $rc = 0 ] || fail "a note with a <WORD> in it: exit $rc ($(cat "$T/err"))"

HERE_LINE="**Ada is at the computer**"
grep -qF "$HERE_LINE" "$f" && fail "a helper with no --here is told that the owner is here"
run helper --run 11 --n 10 --here --slot 1 --note "Only the README."; rc=$?
f=$B/helper-11-10.md
[ $rc = 0 ] || fail "helper --here: exit $rc ($(cat "$T/err"))"
left "$f" '<PR>'
n=$(grep -n 'Run the tests with make' "$f" | cut -d: -f1)
[ -n "$n" ] && grep -qF "$HERE_LINE" < <(tail -n +"$n" "$f") || fail "helper --here: no part for an owner who is here, after the project's"
grep -qx 'Your slot is 1.' "$f" && [ "$(tail -1 "$f")" = "Only the README." ] || fail "helper --here: the options after it are lost"
run planner --run 11 --n 7 --here; rc=$?
[ $rc = 2 ] || fail "planner --here: exit $rc, not 2"

run reviewer --run 11 --n 8 --pr 52; rc=$?
f=$B/reviewer-11-pr52.md
[ $rc = 0 ] || fail "reviewer: exit $rc ($(cat "$T/err"))"
left "$f"
grep -q '52' "$f" || fail "reviewer: the pull request is not filled in"
run planner --run 11 --n "7 8 9"; rc=$?
[ $rc = 0 ] && grep -q '#7 #8 #9' "$B/planner-11-7.md" || fail "planner: exit $rc, or the list is not in it ($(cat "$T/err"))"
left "$B/planner-11-7.md"
grep -q 'model:\*' "$B/planner-11-7.md" && fail "planner: a model line, with no models.guide set"
echo "- Engines: model:fable." >"$M/.claude/ap/models.md"
write_config "$M" "{ $CONFIG, \"models\": { \"default\": \"opus\", \"guide\": \".claude/ap/models.md\" } }"
run planner --run 11 --n "7 8"; rc=$?
[ $rc = 0 ] && grep -q 'no `model:\*` label: add the one `.claude/ap/models.md` says' "$B/planner-11-7.md" ||
  fail "planner: exit $rc, or no model line with models.guide set ($(cat "$T/err"))"
write_config "$M" "{ $CONFIG }"
run planner --run 11 --n "7 8"; rc=$?
[ $rc = 0 ] && ! grep -q 'Only what changed since' "$B/planner-11-7.md" || fail "planner with no --since: exit $rc, or it is told to skip issues"
for since in 2026-12-20T10:15:00Z 2026-12-20T12:15:00+02:00 2026-12-20; do
  run planner --run 11 --n "7 8" --since "$since"; rc=$?
  [ $rc = 0 ] && grep -qF -- "--search \"updated:>=$since\"" "$B/planner-11-7.md" && grep -q 'gh issue view 11 --json comments' "$B/planner-11-7.md" ||
    fail "planner --since $since: exit $rc, or the time or the run is not in it ($(cat "$T/err"))"
  left "$B/planner-11-7.md"
done
for since in yesterday '2026-12-20"; date' 2026-12-20T10:15; do
  run planner --run 11 --n 7 --since "$since"; rc=$?
  [ $rc = 2 ] || fail "planner --since '$since': exit $rc, not 2"
done
# Work for one kind of computer: a step for the others, with its label and folders; none on that kind.
write_config "$M" "{ $CONFIG, \"computers\": { \"mac\": { \"only\": [\"needs-mac\"], \"paths\": [\"ios\", \"apps/mac\"] }, \"windows\": { \"only\": [\"needs-windows\"] } } }"
AP_SYSTEM=linux run planner --run 12 --n "7 8"; rc=$?
[ $rc = 0 ] && grep -qF 'Only a mac can build and test `ios` and `apps/mac`' "$B/planner-12-7.md" &&
  grep -qF -- '--add-label needs-mac' "$B/planner-12-7.md" && ! grep -q 'needs-windows' "$B/planner-12-7.md" ||
  fail "planner on linux with computers: exit $rc, or its step is wrong ($(cat "$T/err"))"
left "$B/planner-12-7.md"
AP_SYSTEM=mac run planner --run 12 --n "7 8"; rc=$?
[ $rc = 0 ] && ! grep -q 'needs-mac' "$B/planner-12-7.md" || fail "planner on a mac: exit $rc, or it splits the mac's work off"

# The planner and run's command for --since pick the same summary, and the time that run looks for in it is written as the planner's brief says.
grep -qF 'Started: <the time you noted>. Read:' "$B/planner-11-7.md" && grep -qF '"Started: (?<t>' "$ROOT/plugins/ap/skills/run/SKILL.md" ||
  fail "the planner's summary and run's command for --since do not name the same line"
pick=$(grep -o "\[\.comments\[\].*| last" "$ROOT/plugins/ap/skills/run/SKILL.md")
[ -n "$pick" ] && grep -qF -- "$pick" "$B/planner-11-7.md" || fail "the planner and run's command for --since pick another summary"
run helper --run 11 --n 7 --since 2026-12-20; rc=$?
[ $rc = 2 ] || fail "helper --since: exit $rc, not 2"
run retro --run 11; rc=$?
[ $rc = 0 ] || fail "retro: exit $rc ($(cat "$T/err"))"
left "$B/retro-11.md" '<M>'

# What it cannot fill, or does not know.
rm -rf "$B"
run reviewer --run 11 --n 8; rc=$?
[ $rc = 2 ] && grep -q '<PR>' "$T/err" || fail "a reviewer with no --pr: exit $rc, $(cat "$T/err")"
[ ! -e "$B/reviewer-11-8.md" ] || fail "a brief with a word left was written"
write_config "$M" '{ "repo": "o/n", "owner": "Ada" }'
run helper --run 11 --n 7; rc=$?
[ $rc = 2 ] && grep -q '<CHECK>' "$T/err" || fail "no check set: exit $rc, $(cat "$T/err")"
run nobody --run 11; rc=$?
[ $rc = 2 ] || fail "an unknown brief: exit $rc, not 2"
run helper --run 11 --n 7 --colour red; rc=$?
[ $rc = 2 ] || fail "an unknown option: exit $rc, not 2"
run helper --run 11 --n; rc=$?
[ $rc = 2 ] || fail "--n with no value: exit $rc, not 2"
run helper --run 11 --n 7 --worktree ap-1; rc=$?
[ $rc = 2 ] || fail "--worktree with a slot's own worktree: exit $rc, not 2"

[ "$FAILED" = 0 ] && echo "brief: ok"
exit "$FAILED"
