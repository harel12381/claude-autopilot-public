#!/usr/bin/env bash
# Tests ap-wait-list, the wait of a run whose list is empty, with a fake ap-list and a fake gh (first on
# PATH) that answer from files of the test:
#   - an issue that can start: `list`, then the whole list; the options after -- reach ap-list;
#   - only issues of --skip, or ones that need an open issue (--needs), while another run goes on:
#     it waits, and ends with `list` when the needed issue is closed, or a new issue is there;
#   - nothing to take, and no other open run issue that changed in the last 6 hours: `over`; its own run
#     issue, an old one and one that is no run do not count;
#   - its longest wait: `again`; ap-list or gh failed 3 times in a row: exit 2; once: it goes on;
#   - wrong arguments: exit 2.
#
#   bash tests/wait-list-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILED=0
fail() { echo "wait-list-test: $*" >&2; FAILED=1; }
M=$T/main
g init -q -b main "$M" && g -C "$M" commit -q --allow-empty -m init && add_origin "$M" || exit 1
write_config "$M" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main" }'

# The fake ap-list prints $T/list.<how many times it ran>, or else $T/list. The fake gh runs the script's
# own filter on the run issues of $T/others, with jq.
mkdir "$T/bin"
cat >"$T/bin/ap-list" <<EOF
#!/usr/bin/env bash
n=\$((\$(cat "$T/ran" 2>/dev/null || echo 0) + 1)); echo "\$n" >"$T/ran"; echo "\$*" >"$T/list-args"
f=$T/list; [ ! -f "$T/list.\$n" ] || f=$T/list.\$n
[ "\$(cat "\$f")" != fails ] || { echo "ap-list: gh could not list" >&2; exit 2; }
cat "\$f"
EOF
cat >"$T/bin/gh" <<EOF
#!/usr/bin/env bash
case "\$*" in
  "issue view "*) f=$T/state-\$3; [ ! -f "\$f.\$(cat "$T/ran")" ] || f=\$f.\$(cat "$T/ran"); cat "\$f" ;;
  "issue list "*) [ "\$(cat "$T/others")" != fails ] || { echo "HTTP 502" >&2; exit 1; }
    while [ "\$1" != --jq ]; do shift; done
    jq -r "\$2" "$T/others" ;;
  *) echo "fake gh: no answer for \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh" "$T/bin/ap-list"
export PATH="$T/bin:$PATH" AP_WAIT_LIST_EVERY_S=1 AP_WAIT_LIST_MAX_S=20
command -v jq >/dev/null || { echo "wait-list-test: NOT run: it needs jq"; exit 0; }

run_issue() { # number, title, how many minutes ago it changed
  jq -n --argjson n "$1" --arg t "$2" --argjson m "$3" '{number: $n, title: $t, updatedAt: (now - $m * 60 | todate)}'
}
others() { jq -s . >"$T/others"; } # the open run issues, from stdin
new() { rm -f "$T"/list* "$T"/state-* "$T/ran"; } # a new case
waits() { # its first line, its exit code, args...
  local first=$1 want=$2 rc=0
  shift 2
  (cd "$M" && ap-wait-list "$@" >"$T/out" 2>"$T/err") || rc=$?
  [ "$rc" = "$want" ] && [ "$(head -1 "$T/out")" = "$first" ] ||
    fail "$*: exit $rc, not $want, or not '$first': $(cat "$T/out" "$T/err")"
}
ran() { [ "$(cat "$T/ran")" = "$1" ] || fail "$2: ap-list ran $(cat "$T/ran") times, not $1"; }
ANOTHER='[autopilot] Run of today'

{ run_issue 9 "$ANOTHER" 1; run_issue 8 "$ANOTHER (second)" 30; } | others
new; printf '#30 P1 iPhone screen\n#31 P2 More\n' >"$T/list"
waits list 0 9 -- --run r1 --not size:L
[ "$(tail -n +2 "$T/out")" = "$(cat "$T/list")" ] || fail "the list is not all there: $(cat "$T/out")"
[ "$(cat "$T/list-args")" = "--run r1 --not size:L" ] || fail "ap-list got: $(cat "$T/list-args")"
ran 1 "an issue at once"

# Done with #30, and #31 waits for #12, which is closed at the third look.
new; printf '#30 P1 iPhone screen\n#31 P2 More\n' >"$T/list"
echo OPEN >"$T/state-12"; echo CLOSED >"$T/state-12.3"; echo CLOSED >"$T/state-11"
waits list 0 '#9' --skip "#30 29" --needs 31:12 --needs '#31:#11'
ran 3 "a needed issue"
# A new issue, at the second look.
new; echo "no issue to take" >"$T/list"; echo '#40 P1 New' >"$T/list.2"
waits list 0 9
ran 2 "a new issue"

# No other run: its own, one from yesterday, and one that is no run.
{ run_issue 9 "$ANOTHER" 1; run_issue 7 "$ANOTHER" 1500; run_issue 6 'In parts' 2; } | others
new; echo "no issue to take" >"$T/list"
waits over 0 9
ran 1 "no other run"
new; echo '#30 P1 iPhone screen' >"$T/list"; echo OPEN >"$T/state-12"
waits over 0 9 --needs 30:12

{ run_issue 8 "$ANOTHER" 1; } | others
new; echo "no issue to take" >"$T/list"
AP_WAIT_LIST_MAX_S=2 waits again 0 9
new; echo fails >"$T/list"
waits "" 2 9
ran 3 "ap-list fails"
new; echo '#40 P1 New' >"$T/list"; echo fails >"$T/list.1"
waits list 0 9
new; echo "no issue to take" >"$T/list"; echo fails >"$T/others"
waits "" 2 9
grep -q "HTTP 502" "$T/err" || fail "gh fails: its words are not there: $(cat "$T/err")"

for wrong in "" "word" "9 --needs 3" "9 --skip" "9 30"; do
  read -r -a words <<<"$wrong"
  waits "" 2 "${words[@]}"
done

[ "$FAILED" = 0 ] && echo "ap-wait-list: ok"
exit "$FAILED"
