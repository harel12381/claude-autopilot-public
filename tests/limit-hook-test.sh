#!/usr/bin/env bash
# Tests ap-limit-hook, the plugin's StopFailure hook (hooks/hooks.json), with the JSON Claude Code
# gives a hook on stdin, and lib/usage-limit.sh, which reads the limit's end from the message:
#   - the end of the limit: am, pm, midnight, noon, no minutes, a 24-hour clock, tomorrow, a
#     session limit that just passed (also over midnight), a weekly one almost a day away, another
#     day, no time at all, and the server's own short limits;
#   - after the limit's end and the margin it exits 2, with the run's id and what to do on stderr;
#   - it does that also between `ap-run end` and the end of the session's closing steps;
#   - it exits 0 at once, with no words: no run (then it makes no folder either), a run of another session, a run not seen for 12
#     hours, a limit that ends another day, an input it cannot read, a folder that
#     is no git repository, and a bash older than 5 (where this computer has one);
#   - of several at once (the manager and its helpers) one waits, and the others exit 0: the one
#     whose limit ends first, whichever came first; one that was killed is replaced;
#   - the one that waits exits 0 when its run ends, when another session leads the run, or when the
#     program that started it (Claude Code) is gone;
#   - a run that waits is not taken for one that was closed;
#   - hooks/hooks.json is valid JSON and runs this script for a usage limit, in the background,
#     with more time than the longest wait.
#
#   bash tests/limit-hook-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
# shellcheck source=plugins/ap/lib/usage-limit.sh
source "$ROOT/plugins/ap/lib/usage-limit.sh"
T=$(mktemp -d)
WAITING=() # the hooks started in the background, stopped at the end
trap 'for p in "${WAITING[@]}"; do kill "$p" 2>/dev/null; done; rm -rf "$T"' EXIT
FAILED=0
fail() { echo "limit-hook-test: $*" >&2; FAILED=1; }
export AP_LIMIT_MARGIN_S=0 AP_LIMIT_STEP_S=0.2
unset CLAUDE_CODE_SESSION_ID # of the session this test runs in

# --- The end of the limit ---
left() { # now (H:M:S), message, the seconds it must say ("later": more than a day)
  local h m s got
  IFS=: read -r h m s <<<"$1"
  got=$(limit_left "$2" $((10#$h * 3600 + 10#$m * 60 + 10#$s))) || got=later
  [ "$got" = "$3" ] || fail "at $1, '$2': $got, not $3"
}
left 15:24:28 "You've hit your 5-hour limit · resets 5:50pm (Asia/Jerusalem)" 8732
left 00:38:00 "You've hit your session limit · resets 2:50am (Asia/Jerusalem) · out of usage credits" 7920
left 21:38:00 "You've hit your session limit · resets 2:50am" 18720
left 18:00:00 "You've hit your weekly limit · resets 7pm (Asia/Jerusalem)" 3600
left 23:00:00 "You've hit your session limit · resets 12:00am" 3600
left 11:00:00 "You've hit your Opus limit · resets 12:30pm" 5400
left 07:00:00 "resets 08:09am" 4140
left 15:00:00 "resets 15:45" 2700
left 15:00:00 "resets at 3:45 PM." 2700
left 02:50:40 "You've hit your session limit · resets 2:50am" 0
left 00:00:30 "You've hit your 5-hour limit · resets 11:59pm" 0
left 00:10:00 "You've hit your weekly limit · resets 11:30pm" 84000
left 04:00:00 "You've hit your Opus limit · resets 2:50am" 82200
left 10:00:00 "You've hit your weekly limit · resets Dec 13 at 7pm (Asia/Jerusalem)" later
left 10:00:00 "You've hit your weekly limit · resets Mon 12:00am" later
left 10:00:00 "You've hit your session limit" 18000
left 10:00:00 "API Error: Server is temporarily limiting requests (not your usage limit)" 0
left 10:00:00 "API Error: Request rejected (429) · this may be a temporary capacity issue" 0
left 10:00:00 "API Error: Rate limit reached" 0

# --- The hook ---
M=$T/main
g init -q -b main "$M" && g -C "$M" commit -q --allow-empty -m init || exit 1
mkdir "$T/other"
DIR=$M/.git/ap-autopilot
run() { # session, ap-run's arguments
  (cd "$M" && CLAUDE_CODE_SESSION_ID=$1 ap-run "${@:2}" 2>"$T/run-err") || fail "ap-run ${*:2}: $(cat "$T/run-err")"
}
message() { # seconds from now: the limit's message for that time
  LC_ALL=C printf "You've hit your session limit · resets %(%I:%M%p)T (Asia/Jerusalem)" $((EPOCHSECONDS + $1))
}
input() { # session, message, [more fields]
  printf '{"session_id":"%s","cwd":"/x","hook_event_name":"StopFailure",%s"error":"rate_limit","last_assistant_message":"%s"}' \
    "$1" "${3:-}" "$2"
}
hook() { # folder, input, [bash]: runs the hook to its end; its exit code, its words in $T/err
  (cd "$1" && "${3:-bash}" "$BIN/ap-limit-hook" <<<"$2" >"$T/out" 2>"$T/err")
}
silent() { # what for, then the arguments of hook: exit 0 at once, and no wait is left behind
  hook "${@:2}"; local rc=$?
  [ $rc = 0 ] || fail "$1: exit $rc: $(cat "$T/err")"
  [ -z "$(ls "$DIR"/limit-* 2>/dev/null)" ] || fail "$1: it waited"
}
wakes() { # what for: a limit of the session s1 that is over wakes it
  hook "$M" "$(input s1 "$over")"; local rc=$?
  [ $rc = 2 ] || fail "$1: exit $rc, not 2: $(cat "$T/err")"
}
over=$(message 0) hour=$(message 3600)

silent "no run" "$M" "$(input s1 "$over")"
[ ! -e "$DIR" ] || fail "it made a folder in a repository where no run was started"
A=$(run s1 start)
silent "a run of another session" "$M" "$(input s2 "$over")"
silent "a limit that ends another day" "$M" "$(input s1 "You've hit your weekly limit · resets Dec 13 at 7pm")"
silent "an input it cannot read" "$M" "no json"
silent "no git repository" "$T/other" "$(input s1 "$over")"
backdate "$DIR/session-$A" $((13 * 60))
silent "a run not seen for 13 hours" "$M" "$(input s1 "$over")"
run s1 alive "$A"
# shellcheck disable=SC2016 # the old bash fills it in
if old=$(/bin/bash -c 'echo "${BASH_VERSINFO[0]}"' 2>/dev/null) && [ "$old" -lt 5 ]; then
  silent "bash $old" "$M" "$(input s1 "$over")" /bin/bash
fi

start=$EPOCHSECONDS
AP_LIMIT_MARGIN_S=3 wakes "after the limit's end"
[ $((EPOCHSECONDS - start)) -ge 3 ] || fail "it did not wait the margin: $((EPOCHSECONDS - start)) s"
grep -qF "$A" "$T/err" || fail "the words do not name the run: $(cat "$T/err")"
grep -qF "After a usage limit" "$T/err" || fail "the words do not say what to do: $(cat "$T/err")"
grep -qF "**After a usage limit" "$ROOT/plugins/ap/skills/run/SKILL.md" || fail "the run skill has no part \"After a usage limit\""
[ ! -e "$DIR/limit-$A" ] || fail "it left its wait behind after it woke the session"

# The manager and its helpers at once, for a limit that ends in an hour.
wait_in_background() { # number, input: runs the hook; its exit code in $T/rc-<number>
  { rc=0; (cd "$M" && exec bash "$BIN/ap-limit-hook") <<<"$2" 2>"$T/err-$1" || rc=$?; echo $rc >"$T/rc-$1"; } &
}
ended() { [ "$(cat "$T"/rc-* 2>/dev/null | wc -l)" -eq "$1" ]; } # how many ended
waiter() { cut -d' ' -f1 "$DIR/limit-$1" 2>/dev/null; } # run id: the process that waits
waits_until() { cut -d' ' -f2 "$DIR/limit-$1" 2>/dev/null; } # run id: the limit's end it waits for
waiter_runs() { local p; p=$(waiter "$1") && [ -n "$p" ] && pid_runs "$p"; }
all_silent() { # what for
  [ "$(sort -u "$T"/rc-*)" = 0 ] || fail "$1: exit codes $(cat "$T"/rc-* | paste -sd' ' -)"
  [ -z "$(cat "$T"/err-*)" ] || fail "$1: words: $(cat "$T"/err-*)"
}
wait_in_background 1 "$(input s1 "$hour")"
for n in 2 3 4; do wait_in_background $n "$(input s1 "$hour" '"agent_id":"a1","agent_type":"helper",')"; done
wait_until 60 ended 3 || fail "of 4 hooks at once, not 3 ended: $(ls "$T"/rc-* 2>/dev/null | wc -l)"
all_silent "the hooks that do not wait"
waiter_runs "$A" || fail "no hook waits for the limit's end"
WAITING+=("$(waiter "$A")")
for f in run session limit; do backdate "$DIR/$f-$A" $((13 * 60)); done
seen() { [ -z "$(find "$DIR" -name "*-$A" -mmin +60)" ]; }
wait_until 60 seen || fail "a run that waits for a limit's end counts as closed: $(find "$DIR" -name "*-$A" -mmin +60)"

# Limits that end at other times: the earliest end counts, whichever hook came first.
first=$(waits_until "$A")
wait_in_background 5 "$(input s1 "$(message 7200)" '"agent_id":"a2",')"
wait_until 60 ended 4 || fail "a hook with a later end did not leave the wait to the first"
[ "$(waits_until "$A")" = "$first" ] || fail "a later end took the place of an earlier one"
wait_in_background 6 "$(input s1 "$(message 1800)" '"agent_id":"a3",')"
wait_until 60 ended 5 || fail "the first hook still waits beside one with an earlier end"
[ "$(waits_until "$A")" -lt "$first" ] && waiter_runs "$A" || fail "no hook waits for the earlier end"
WAITING+=("$(waiter "$A")")
all_silent "the hooks with a later end"
# Two that write at the same moment: the one with the earlier end takes its place back.
early=$(cat "$DIR/limit-$A")
echo "$$ $((first + 7200))" >"$DIR/limit-$A"
back() { [ "$(cat "$DIR/limit-$A")" = "$early" ]; }
wait_until 60 back || fail "a later end that was written last kept the place: $(cat "$DIR/limit-$A")"
run s1 end "$A" >/dev/null
wait_until 60 ended 6 || fail "the hook still waits after its run ended"
all_silent "the run ended while it waited"

# The closing steps after `ap-run end`: the session still counts, and a hook that was killed is
# replaced.
wakes "a limit after ap-run end"
sleep 60 & dead=$!; kill $dead; wait $dead 2>/dev/null
echo "$dead $((EPOCHSECONDS - 60))" >"$DIR/limit-$A"
wakes "a limit after a hook that was killed"

rm -f "$T"/rc-* "$T"/err-*
B=$(run s1 start)
wait_in_background 1 "$(input s1 "$hour")"
wait_until 60 waiter_runs "$B" || fail "no hook waits for the second run"
WAITING+=("$(waiter "$B")")
run s2 alive "$B"
wait_until 60 ended 1 || fail "the hook still waits after another session took the run"
all_silent "another session took the run"

# The program that starts the hook is stopped while the hook waits, and a new session's hook waits
# for a later end: the old one, at its next look, leaves the place to it.
input s2 "$hour" >"$T/input"
AP_LIMIT_STEP_S=3 bash -c 'cd "$1" && { bash "$2" <"$3" 2>"$4" & } && exec sleep 300' _ "$M" "$BIN/ap-limit-hook" "$T/input" "$T/err-1" &
claude=$!
WAITING+=("$claude")
wait_until 60 waiter_runs "$B" || fail "no hook waits for the third run"
left_over=$(waiter "$B")
WAITING+=("$left_over")
kill "$claude"; wait "$claude" 2>/dev/null
newer="$$ $((EPOCHSECONDS + 9000))"
echo "$newer" >"$DIR/limit-$B"
gone() { ! pid_runs "$left_over"; }
wait_until 60 gone || fail "the hook still waits after the program that started it is gone"
[ "$(cat "$DIR/limit-$B")" = "$newer" ] || fail "a hook whose program is gone took the place of the new one"
[ -z "$(cat "$T/err-1")" ] || fail "a hook whose program is gone says: $(cat "$T/err-1")"

# --- hooks/hooks.json ---
out=$(hook_entries StopFailure rate_limit)
[[ $out == *'${CLAUDE_PLUGIN_ROOT}/bin/ap-limit-hook'* && $out == *'"asyncRewake": true'* ]] ||
  fail "hooks.json does not run ap-limit-hook in the background for a usage limit: $out"
[[ $out =~ \"timeout\":\ ([0-9]+) ]] && [ "${BASH_REMATCH[1]}" -gt $((24 * 3600 + 300)) ] ||
  fail "hooks.json stops ap-limit-hook before the longest wait: $out"

[ "$FAILED" = 0 ] && echo "ap-limit-hook: ok"
exit "$FAILED"
