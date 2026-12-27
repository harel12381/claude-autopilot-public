#!/usr/bin/env bash
# Tests ap-list, the run's list of issues, with a fake `gh` (first on PATH) that answers each list
# from a file of the test, and cuts it where gh does (fake-gh-list.py):
#   - the order: the issues a stop left in the middle first, then the approved look-back issues,
#     then P0 to P3 (the lower number first); the labels a run leaves out stay out, and so do the
#     ones given with --leave-out;
#   - a stopped issue is one with status:in-progress whose last comment starts with
#     **Stopped in the middle.**; while another run goes on it is left out, and says why;
#   - an issue in progress that nobody holds and no stop left in the middle is said, with the day of
#     its last change, whatever the label limit; one that somebody holds, here or elsewhere, is not,
#     nor one that another label keeps out (a --leave-out label too);
#   - an approved look-back issue is a [retro] issue with a **Decided** comment: it passes a kind
#     or --label limit, and a --not limit can still leave it out;
#   - the label limit: --label <l> (every --label is needed), --label <a>,<b> (either one),
#     --not <l>, alone and together; every P0 is kept, whatever its labels;
#   - issue numbers: only those, in that order, with the same limit; a closed one is said;
#   - an issue with an open pull request or a branch on origin named for it is left out and
#     said (`open PR #M`, `branch <name>`), unless it is named or was stopped in the middle;
#   - an issue someone else holds (ap-claim; the same person on another computer too) is left
#     out and said, named or stopped too; one held on this computer is taken; claims that cannot
#     be read stop the list (exit 2);
#   - a branch whose last commit is the head of a merged pull request leaves no issue out; one with a
#     commit after it does;
#   - `computers`: an issue that needs another kind of computer is left out, named or not; a computer
#     of a kind with labels takes only its own issues, every P0 and what it holds, unless the issues
#     are named or with --everything; a wrong setting: exit 2, and it says which;
#   - an issue with more than 100 comments: the last one counts, and a **Decided** after the 100th;
#   - a list that gh cannot give, or an issue it cannot read again: exit 2, with gh's words;
#   - many open issues: all of them are read, also the oldest; each list that is longer than gh
#     gives is named in a "not complete:" line, and a named issue that is not in it is not said to
#     be closed.
#
#   bash tests/list-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILED=0
fail() { echo "list-test: $*" >&2; FAILED=1; }
M=$T/main
g init -q -b main "$M" && g -C "$M" commit -q --allow-empty -m init && add_origin "$M" || exit 1
echo ".claude/" >>"$M/.git/info/exclude"
write_config "$M" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main" }'

mkdir "$T/bin" "$T/gh"
cat >"$T/bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$T/gh-calls"
case "\$*" in
  *"--label status:in-progress"*) f=in_progress ;;
  *"[retro] in:title"*) f=lookback ;;
  "pr list"*"--state merged"*) f=merged_heads ;;
  "pr list"*) f=prs ;;
  "issue view "*) f=view ;;
  "issue list"*) f=issues ;;
  *) echo "fake gh: no answer for \$*" >&2; exit 1 ;;
esac
[ "\${FAKE_GH_FAIL:-}" != "\$f" ] || { echo "HTTP 502: bad gateway" >&2; exit 1; }
exec "$PY" -I "$ROOT/tests/fake-gh-list.py" "$T/gh/\$f.json" "\$@"
EOF
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"

issue() { # number, title, labels...
  local n=$1 t=$2 l
  shift 2
  l=$(printf '{"name":"%s"},' "$@")
  printf '{"number":%s,"title":"%s","labels":[%s]}' "$n" "$t" "${l%,}"
}
{
  echo "["
  issue 1 'App bug' P2 type:bug area:app; echo ","
  issue 2 'Main is red' P0 type:chore area:engine; echo ","
  issue 3 'Ask' P1 type:bug status:waiting-for-owner; echo ","
  issue 5 'Map bug' P1 type:bug area:map; echo ","
  issue 6 'Big app bug' P3 type:bug area:app size:L; echo ","
  issue 7 'Engine bug' P2 type:bug area:engine; echo ","
  issue 8 'App feature' P1 type:feature area:app; echo ","
  issue 9 'Blocked' P1 type:bug status:blocked; echo ","
  issue 10 '[inbox] a note' inbox; echo ","
  issue 12 'Stopped bug' P2 type:bug area:app status:in-progress; echo ","
  issue 13 'Stopped chore' P3 type:chore status:in-progress; echo ","
  issue 15 '[autopilot] Run of today' tracking; echo ","
  issue 18 'Working' P1 type:bug status:in-progress; echo ","
  issue 23 'Ask on the way' P1 status:in-progress status:waiting-for-owner; echo ","
  issue 24 'In parts' tracking status:in-progress; echo ","
  issue 20 '[retro] Lessons from the run of one day' P2 type:chore area:tooling; echo ","
  issue 21 '[retro] Lessons waiting' P2 type:chore area:tooling status:waiting-for-owner; echo ","
  issue 22 '[retro] Lessons not decided' P2 type:chore area:tooling
  echo "]"
} >"$T/gh/issues.json"
cat >"$T/gh/in_progress.json" <<'EOF'
[{"number":12,"updatedAt":"2026-12-01T08:00:00Z","comments":[{"body":"Took it."},{"body":"**Stopped in the middle.** The branch has the fix."}]},
 {"number":13,"updatedAt":"2026-12-02T08:00:00Z","comments":[{"body":"\n**Stopped in the middle.** Half done."}]},
 {"number":23,"updatedAt":"2026-12-03T08:00:00Z","comments":[]},
 {"number":24,"updatedAt":"2026-12-03T08:00:00Z","comments":[]},
 {"number":18,"updatedAt":"2026-12-03T08:00:00Z","comments":[{"body":"**Stopped in the middle.** Once."},{"body":"Went on with it."}]}]
EOF
cat >"$T/gh/lookback.json" <<'EOF'
[{"number":20,"comments":[{"body":"**Decided** (Dana, 2026-11-01)\n1. yes"},{"body":"Point 1 is half done."}]},
 {"number":21,"comments":[{"body":"**Decided** (Dana)\n1. no"}]},
 {"number":22,"comments":[{"body":"A note, nothing decided."}]}]
EOF

list() { # name, args...: ap-list in the main checkout; $T/<name>.out, .err, .rc, and the numbers
  local name=$1
  shift
  : >"$T/gh-calls"
  (cd "$M" && ap-list "$@" >"$T/$name.out" 2>"$T/$name.err"; echo $? >"$T/$name.rc")
  grep -oE '^#[0-9]+' "$T/$name.out" | tr -d '#' | paste -sd' ' - >"$T/$name.nums"
}
takes() { # name, args..., then "--", then the numbers it must list, in order
  local name=$1 args=() want
  shift
  while [ "$1" != -- ]; do args+=("$1"); shift; done
  shift
  want="$*"
  list "$name" "${args[@]}"
  [ "$(cat "$T/$name.rc")" = 0 ] || fail "$name: exit $(cat "$T/$name.rc"): $(cat "$T/$name.err")"
  [ "$(cat "$T/$name.nums")" = "$want" ] || fail "$name: takes '$(cat "$T/$name.nums")', not '$want': $(cat "$T/$name.out")"
}
nobody() { # name, the lines on issues in progress that nobody holds, "" for none
  local got
  got=$(grep "nobody holds" "$T/$1.out")
  [ "$got" = "$2" ] || fail "$1: in progress, and nobody holds it: '$got', not '$2'"
}
says() { grep -qF -- "$2" "$T/$1.out" || fail "$1: no '$2' in: $(cat "$T/$1.out")"; }

# No limit: stopped (P2, P3), the look back, then the rest by priority and number.
takes all -- 12 13 20 2 5 8 1 7 22 6
says all "#12 P2 Stopped bug area:app (stopped in the middle)"
says all "#20 P2 [retro] Lessons from the run of one day area:tooling (approved look back)"
says all "#6 P3 Big app bug area:app size:L"
FORGOTTEN="left out: #18 (in progress, but nobody holds it; last change 2026-12-03)"
nobody all "$FORGOTTEN"
[ "$(wc -l <"$T/gh-calls")" -eq 5 ] || fail "all: not one gh call per list: $(cat "$T/gh-calls")"
grep -q -- "--repo o/n" "$T/gh-calls" || fail "all: gh is not asked about the repo of ap.json: $(cat "$T/gh-calls")"
takes leave --leave-out area:map -- 12 13 20 2 8 1 7 22 6

# A kind: the look back still comes, a stopped issue of another kind is left out and said.
takes bugs --label type:bug -- 12 20 2 5 1 7 6
says bugs "left out: #13"
says bugs "label limit: type:bug"
# Two labels, both needed; either of two; not one; and all together.
takes bugs-app --label type:bug --label area:app -- 12 20 2 1 6
takes app-or-map --label area:app,area:map -- 12 20 2 5 8 1 6
says app-or-map "label limit: area:app or area:map"
nobody app-or-map "$FORGOTTEN"
list session --leave-out type:bug
nobody session ""
takes not-engine --not area:engine -- 12 13 20 2 5 8 1 22 6
takes not-tooling --not area:tooling -- 12 13 2 5 8 1 7 6
takes together --label type:bug --label area:app,area:map --not size:L -- 12 20 2 5 1
says together "label limit: type:bug, area:app or area:map, not size:L"

# Another run goes on: the stopped issues are left out, and the list says why.
run=$(cd "$M" && ap-run start) || fail "ap-run start failed"
takes other -- 20 2 5 8 1 7 22 6
says other "left out: #12 (stopped in the middle, but another run goes on: $run)"
takes mine --run "$run" -- 12 13 20 2 5 8 1 7 22 6
(cd "$M" && ap-run end "$run" >/dev/null 2>&1)

# Long issues: a list has only the first 100 comments of each. #18's last comment is a stop now, #12's
# is not any more, and #22 is decided after its 100th.
cp "$T/gh/in_progress.json" "$T/gh/lookback.json" "$T"
cat >"$T/gh/in_progress.json" <<EOF
[{"number":12,"updatedAt":"2026-12-04T08:00:00Z","comments":$(comments 101 "**Stopped in the middle.** Once." "Went on with it.")},
 {"number":18,"updatedAt":"2026-12-05T08:00:00Z","comments":$(comments 117 "**Stopped in the middle.** Half done.")}]
EOF
echo "[{\"number\":22,\"comments\":$(comments 101 "**Decided** (Dana)")}]" >"$T/gh/lookback.json"
takes long -- 18 22 2 5 8 1 7 20 6
nobody long "left out: #12 (in progress, but nobody holds it; last change 2026-12-04)"
[ "$(grep -c "^issue view" "$T/gh-calls")" = 3 ] || fail "long: not each long issue is read again: $(cat "$T/gh-calls")"
FAKE_GH_FAIL=view list noview
[ "$(cat "$T/noview.rc")" = 2 ] && grep -q "gh could not list in_progress: HTTP 502" "$T/noview.err" ||
  fail "gh could not read an issue again: exit $(cat "$T/noview.rc"): $(cat "$T/noview.err")"
mv "$T/in_progress.json" "$T/lookback.json" "$T/gh/"

# Issue numbers: only those, in that order, with the limit (a P0 is kept); a closed one is said.
takes named --label type:bug 7 8 99 2 -- 7 2
says named "left out: #8 (not in the label limit)"
says named "left out: #99 (not open)"

# Another session may be on an issue: an open pull request or a branch on origin names it.
cat >"$T/gh/prs.json" <<'EOF'
[{"number":40,"headRefName":"fix/7-engine-bug"},{"number":41,"headRefName":"fix/12-stopped-bug"}]
EOF
g -C "$M" update-ref refs/remotes/origin/feat/1-app-bug HEAD
takes busy -- 12 13 20 2 5 8 22 6
says busy "left out: #7 (open PR #40)"
says busy "left out: #1 (branch feat/1-app-bug)"
takes busy-named 1 7 -- 1 7
g -C "$M" update-ref -d refs/remotes/origin/feat/1-app-bug
rm "$T/gh/prs.json"

# Claims: an issue someone else holds is left out and said, named or stopped too; one the tester
# holds on this computer is not. The same person on another computer is someone else.
claim() { (cd "$M" && AP_CLAIM_USER=$1 AP_CLAIM_COMPUTER=$2 ap-claim take "${@:3}" >/dev/null) || fail "could not claim ${*:3}"; }
claim sam pc2 5 12
claim tester laptop 8
claim tester test-pc 2 18
takes held -- 13 20 2 1 7 22 6
nobody held ""
says held "left out: #5 (held by sam on pc2 since"
says held "left out: #12 (stopped in the middle, held by sam on pc2 since"
says held "left out: #8 (held by tester on laptop since"
takes held-named 5 2 -- 2
says held-named "left out: #5 (held by sam on pc2 since"
says held-named "ap-claim take --force 5)"
g -C "$M" push -q origin :refs/ap-claims/5 :refs/ap-claims/12 :refs/ap-claims/8 :refs/ap-claims/2 :refs/ap-claims/18 || fail "could not remove the claims"
claim sam pc2 18
list held-far
nobody held-far ""
g -C "$M" push -q origin :refs/ap-claims/18 || fail "could not remove the claim"
g -C "$M" remote set-url origin "$T/nowhere.git"
list noclaims
{ [ "$(cat "$T/noclaims.rc")" = 2 ] && grep -q "the claims cannot be read" "$T/noclaims.err"; } ||
  fail "claims that cannot be read: exit $(cat "$T/noclaims.rc"): $(cat "$T/noclaims.err")"
g -C "$M" remote set-url origin "$M.origin.git"

# Wrong arguments, and a list gh cannot give.
list empty --label ""
[ "$(cat "$T/empty.rc")" = 2 ] || fail "an empty --label: exit $(cat "$T/empty.rc")"
list word nothing
[ "$(cat "$T/word.rc")" = 2 ] || fail "a word that is no issue number: exit $(cat "$T/word.rc")"
FAKE_GH_FAIL=lookback list nogh
[ "$(cat "$T/nogh.rc")" = 2 ] && grep -q "HTTP 502" "$T/nogh.err" ||
  fail "gh failed: exit $(cat "$T/nogh.rc"): $(cat "$T/nogh.err")"

# The kind of computer: needs-mac (30, 31, 32) is for a mac; the rest is for the others.
cp "$T/gh/issues.json" "$T/issues.before"; cp "$T/gh/in_progress.json" "$T/progress.before"
cp "$T/gh/lookback.json" "$T/lookback.before"
{
  echo "["
  issue 30 'iPhone screen' P1 area:app needs-mac; echo ","
  issue 31 'iPhone build is red' P0 area:app needs-mac; echo ","
  issue 32 'iPhone, later' P1 needs-mac status:later; echo ","
  issue 33 'Main is red' P0 area:engine; echo ","
  issue 34 'Engine work' P1 area:engine; echo ","
  issue 35 'Held here' P2 area:engine; echo ","
  issue 36 '[retro] Lessons' P2 area:tooling; echo ","
  issue 37 'Merged once' P2 area:map; echo ","
  issue 38 'Merged, then more' P2 area:map
  echo "]"
} >"$T/gh/issues.json"
echo '[]' >"$T/gh/in_progress.json"; echo '[]' >"$T/gh/prs.json"
echo '[{"number":36,"comments":[{"body":"**Decided** (Dana)"}]}]' >"$T/gh/lookback.json"
(cd "$M" && ap-claim take 35 >/dev/null 2>&1) || fail "computers: #35 cannot be claimed"
AP_SYSTEM=mac takes no-setting -- 36 31 33 30 34 35 37 38
write_config "$M" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main", "computers": { "mac": { "only": ["needs-mac"], "paths": ["ios"] } } }'
AP_SYSTEM=linux takes on-linux -- 36 33 34 35 37 38
AP_SYSTEM=MINGW64_NT-10.0 takes on-windows -- 36 33 34 35 37 38
AP_SYSTEM=Darwin takes on-mac -- 31 33 30 35
AP_SYSTEM=mac takes mac-everything --everything -- 36 31 33 30 34 35 37 38
AP_SYSTEM=mac takes mac-limit --not area:app -- 31 33 35
AP_SYSTEM=mac takes mac-named 34 30 -- 34 30
AP_SYSTEM=linux takes linux-named 34 30 -- 34
says linux-named "left out: #30 (needs a mac computer, this one is linux)"
AP_SYSTEM=linux takes linux-everything --everything -- 36 33 34 35 37 38
AP_SYSTEM=mac list mac-json --json
grep -q '"why": "any computer can do it, and a mac takes only needs-mac"' "$T/mac-json.out" || fail "mac-json: no why for #34: $(cat "$T/mac-json.out")"
write_config "$M" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main", "computers": { "macos": { "only": ["needs-mac"] } } }'
list bad-computers
[ "$(cat "$T/bad-computers.rc")" = 2 ] && grep -q "computers takes mac, linux or windows" "$T/bad-computers.err" ||
  fail "a wrong computers: exit $(cat "$T/bad-computers.rc"): $(cat "$T/bad-computers.err")"
write_config "$M" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main" }'

# A branch that is merged leaves nothing out; one with work after the merge does.
merged_at=$(g -C "$M" rev-parse HEAD)
g -C "$M" update-ref refs/remotes/origin/fix/37-map "$merged_at"
g -C "$M" update-ref refs/remotes/origin/fix/38-map "$(g -C "$M" commit-tree -p HEAD -m more 'HEAD^{tree}')"
rm -f "$T/gh/merged_heads.json"
takes branches-open -- 36 31 33 30 34 35
says branches-open "left out: #37 (branch fix/37-map)"
printf '[{"number":70,"headRefName":"fix/37-map","headRefOid":"%s"},{"number":71,"headRefName":"fix/38-map","headRefOid":"%s"}]\n' \
  "$merged_at" "$merged_at" >"$T/gh/merged_heads.json"
takes branches-merged -- 36 31 33 30 34 35 37
says branches-merged "left out: #38 (branch fix/38-map)"
rm "$T/gh/merged_heads.json"
for b in 37-map 38-map; do g -C "$M" update-ref -d "refs/remotes/origin/fix/$b"; done
# The queue of another run that goes on here is that run's; this run's own is not.
(cd "$M" && ap-claim queue --run other 37 >/dev/null 2>&1) || fail "queued: #37 cannot be queued"
: >"$M/.git/ap-autopilot/run-other"
takes queued-by-other --run me 34 37 -- 34
says queued-by-other "left out: #37 (held by tester on test-pc since"
says queued-by-other "waiting in its run"
takes queued-by-me --run other 34 37 -- 34 37
rm "$M/.git/ap-autopilot/run-other"
(cd "$M" && ap-claim release 37 >/dev/null 2>&1) || fail "queued: #37 cannot be released"
(cd "$M" && ap-claim release 35 >/dev/null 2>&1) || fail "computers: #35 cannot be released"
mv "$T/issues.before" "$T/gh/issues.json"; mv "$T/progress.before" "$T/gh/in_progress.json"
mv "$T/lookback.before" "$T/gh/lookback.json"

# More open issues than gh_list asks for: the list says that it was cut.
long_list 5001 >"$T/gh/issues.json"
takes cut-issues 1 7 -- 7
says cut-issues "left out: #1 (not in the list, which was cut)"
says cut-issues "not complete: issues: the list stops at 5000"
# Many, but not that many: the oldest one is there, and nothing is said.
long_list 616 >"$T/gh/issues.json"
list many
[ "$(wc -w <"$T/many.nums" | tr -d ' ')" = 616 ] || fail "616 open issues: it lists $(wc -w <"$T/many.nums")"
takes oldest 1 -- 1
grep "not complete" "$T/many.out" "$T/oldest.out" && fail "616 open issues: a whole list is said to be cut"
# Another list that was cut is named, and the list of issues is not.
long_list 1001 >"$T/gh/lookback.json"
takes cut-lookback 700 99 -- 99
says cut-lookback "left out: #700 (not open)"
[[ "$(grep "^not complete:" "$T/cut-lookback.out")" == "not complete: lookback: the list stops at 1000"* ]] ||
  fail "cut-lookback: not one line that names it: $(cat "$T/cut-lookback.out")"

[ "$FAILED" = 0 ] && echo "ap-list: ok"
exit "$FAILED"
