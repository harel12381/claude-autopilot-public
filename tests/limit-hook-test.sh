#!/usr/bin/env bash
# Tests ap-limit-hook, the plugin's StopFailure hook (hooks/hooks.json), with the JSON Claude Code
# gives a hook on stdin, and lib/usage-limit.sh, which reads the limit's end from the message:
#   - the end of the limit: am, pm, midnight, noon, no minutes, a 24-hour clock, tomorrow, a
#     session limit that just passed (also over midnight), a weekly one almost a day away, another
#     day, no time at all, and the server's own short limits;
#   - after the limit's end and the margin it exits 2, with the run's id and what to do on stderr;
#   - it does that also in the hour after `ap-run end`, for the session's closing steps, and not after
#     that, however many limits the session reaches;
#   - a stop comes before going on, in its words and in the run skill, and when the run's stop-in
#     time is up, its words say only to stop;
#   - each wake in a row waits longer, and after 10 there is none until `ap-run alive` or `hold`;
#   - it exits 0 at once, with no words: no run (then it makes no folder either), a run of another session, a run not seen for 12
#     hours, a limit that ends another day, an input it cannot read, a folder that
#     is no git repository, and a bash older than 5 (where this computer has one);
#   - of several at once (the manager and its helpers) one waits, and the others exit 0: the one
#     whose limit ends first, whichever came first; one that was killed is replaced;
#   - the one that waits exits 0 when its run ends, when another session leads the run, when its
#     session ends (SessionEnd: `/clear`, another chat), but not when another session ends, or when
#     the program that started it (Claude Code) is gone, with each shell that can start it;
#   - a run that waits is not taken for one that was closed;
#   - hooks/hooks.json is valid JSON and runs this script for a usage limit, in the background, with
#     more time than the longest wait, and at the end of a session.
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
session_ends() { # session: Claude Code runs the hook for it, at `/clear` for example
  wait_in_background end "{\"session_id\":\"$1\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"clear\"}"
  wait_until 60 test -s "$T/rc-end" && [ "$(cat "$T/rc-end" "$T/err-end")" = 0 ] ||
    fail "the end of the session $1: exit $(cat "$T/rc-end" 2>/dev/null || echo "none, it waits"), words: $(cat "$T/err-end")"
  rm -f "$T/rc-end"
}
wakes() { # what for, [session, else s1]: a limit of that session that is over wakes it
  hook "$M" "$(input "${2:-s1}" "$over")"; local rc=$?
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
if old=$(/bin/bash -c 'echo "${BASH_VERSINFO[0]}"' 2>/dev/null) && [ "$old" -lt 5 ]; then
  silent "bash $old" "$M" "$(input s1 "$over")" /bin/bash
fi

start=$EPOCHSECONDS
AP_LIMIT_MARGIN_S=3 wakes "after the limit's end"
[ $((EPOCHSECONDS - start)) -ge 3 ] || fail "it did not wait the margin: $((EPOCHSECONDS - start)) s"
grep -qF "$A" "$T/err" || fail "the words do not name the run: $(cat "$T/err")"
grep -qF "After a usage limit" "$T/err" || fail "the words do not say what to do: $(cat "$T/err")"
[ ! -e "$DIR/limit-$A" ] || fail "it left its wait behind after it woke the session"

# A stop comes first: in the words, and in the run skill's part that they name.
before() { # what for, text, a, b: a is in the text, and stands before b
  [[ ${2%%"$4"*} == *"$3"* && $2 == *"$4"* ]] || fail "$1: \"$3\" does not come before \"$4\": $2"
}
words=$(cat "$T/err")
before "the words" "$words" "knows nothing" "go on now"
before "the words" "$words" "stop from the owner" "If there is none, go on now" # the hook cannot see the chat
skill=$(<"$ROOT/plugins/ap/skills/run/SKILL.md")
part=${skill#*"**After a usage limit"}
[ "$part" != "$skill" ] || fail "the run skill has no part \"After a usage limit\""
part=${part%%"## 2. "*}
before "the run skill" "$part" "Claude Code itself" "A stop comes first" # its own wake gets the same steps
before "the run skill" "$part" "knows nothing" "A stop comes first"
before "the run skill" "$part" "ap-run alive" "A stop comes first" # a stop ends the wakes in a row too
before "the run skill" "$part" "A stop comes first" "The helper was cut off"
before "the run skill" "$part" "\`STOPNOW\` wins" "given last"
cut_off=${skill#*"**The helper was cut off**"}
before "the run skill, a helper that was cut off" "${cut_off%%"## "*}" "stop" "SendMessage"
run s1 stop-in "$A" 30 >/dev/null
wakes "a run with a stop-in time that is not up"
grep -qF "go on now" "$T/err" || fail "with 30 minutes left, the words do not say to go on: $(cat "$T/err")"
given=$((EPOCHSECONDS - 1860))
echo "$given $((EPOCHSECONDS - 60))" >"$DIR/stop-$A" # its time came during the limit
wakes "a run with a stop-in time that is up"
before "the words, with the stop-in time up" "$(cat "$T/err")" "stop from the owner" "stop the run at once"
printf -v since 'If there is none after the stop-in of %(%H:%M)T' "$given" # a stop sent after that one replaces it
before "the words, with the stop-in time up" "$(cat "$T/err")" "STOPNOW wins" "$since"
grep -qF "go on now" "$T/err" && fail "with the stop-in time up, the words say to go on: $(cat "$T/err")"
run s1 stop-clear "$A"

# Hooks in the background.
wait_in_background() { # number, input: runs the hook; its exit code in $T/rc-<number>
  { rc=0; (cd "$M" && exec bash "$BIN/ap-limit-hook") <<<"$2" 2>"$T/err-$1" || rc=$?; echo $rc >"$T/rc-$1"; } &
}
ended() { [ "$(cat "$T"/rc-* 2>/dev/null | wc -l)" -eq "$1" ]; } # how many ended
waiter() { cut -d' ' -f1 "$DIR/limit-$1" 2>/dev/null; } # run id: the process that waits
waits_until() { cut -d' ' -f2 "$DIR/limit-$1" 2>/dev/null; } # run id: when it wakes the session
waiter_runs() { local p; p=$(waiter "$1") && [ -n "$p" ] && pid_runs "$p"; }
all_silent() { # what for
  [ "$(sort -u "$T"/rc-*)" = 0 ] || fail "$1: exit codes $(cat "$T"/rc-* | paste -sd' ' -)"
  [ -z "$(cat "$T"/err-*)" ] || fail "$1: words: $(cat "$T"/err-*)"
}

# Wakes in a row: each one waits longer, and there is an end to them.
short="API Error: Request rejected (429)"
run s1 alive "$A"
for n in 1 2 3 4 5 6 7 8 9 10; do wakes "wake $n in a row"; done
silent "wake 11 in a row" "$M" "$(input s1 "$over")"
silent "wake 12 in a row" "$M" "$(input s1 "$short")"
run s1 alive "$A"
wakes "the first wake after ap-run alive"
for n in 2 3 4 5 6 7 8 9 10; do wakes "wake $n in a row"; done
run s1 hold "$A" 1 >/dev/null
wakes "the first wake after ap-run hold"
run s1 alive "$A"
for minutes in 5 10 20 40 60 60; do
  start=$EPOCHSECONDS
  rm -f "$T"/rc-* "$T"/err-*
  AP_LIMIT_MARGIN_S=300 wait_in_background 1 "$(input s1 "$short")"
  wait_until 60 waiter_runs "$A" || fail "no hook waits for a wake after $minutes minutes"
  wait=$(($(waits_until "$A") - start))
  [ $wait -ge $((minutes * 60)) ] && [ $wait -le $((minutes * 60 + EPOCHSECONDS - start)) ] ||
    fail "a wake in a row waits $wait seconds, not $minutes minutes"
  rm -f "$DIR/limit-$A"
  wait_until 60 ended 1 || fail "the hook that waits $minutes minutes does not stop when its wait is deleted"
  wakes "the wake after the one that waited $minutes minutes"
done
run s1 alive "$A"
rm -f "$T"/rc-* "$T"/err-* "$DIR/limit-$A"

# The manager and its helpers at once, for a limit that ends in an hour.
wait_in_background 1 "$(input s1 "$hour")"
for n in 2 3 4; do wait_in_background $n "$(input s1 "$hour" '"agent_id":"a1","agent_type":"helper",')"; done
wait_until 60 ended 3 || fail "of 4 hooks at once, not 3 ended: $(cat "$T"/rc-* 2>/dev/null | wc -l)"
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

# The closing steps after `ap-run end`: the session still counts, for an hour, and a hook that was
# killed is replaced.
wakes "a limit after ap-run end"
sleep 60 & dead=$!; kill $dead; wait $dead 2>/dev/null
echo "$dead $((EPOCHSECONDS - 60))" >"$DIR/limit-$A"
wakes "a limit after a hook that was killed"
backdate "$DIR/session-$A" 50
AP_LIMIT_MARGIN_S=1 wakes "a limit 50 minutes after ap-run end" # it looks at least once while it waits
backdate "$DIR/session-$A" 61
silent "a limit an hour after ap-run end" "$M" "$(input s1 "$over")"

# The closing steps meet a limit of 3 hours: the hour does not pass while the hook waits, so a wake
# that is refused is not the last one. There are 10 of them, and nothing starts that count again.
rm -f "$T"/rc-* "$T"/err-* "$DIR/wakes-$A"
backdate "$DIR/session-$A" 50
wait_in_background 1 "$(input s1 "$(message 10800)")"
wait_until 60 waiter_runs "$A" || fail "no hook waits in the closing steps"
backdate "$DIR/session-$A" 180
closing() { [ -n "$(find "$DIR/session-$A" -mmin -60)" ]; }
wait_until 60 closing || fail "the hour after ap-run end passes while the hook waits"
session_ends s1
wait_until 60 ended 1 || fail "the hook still waits after the session with the closing steps ended"
for n in 1 2 3 4 5 6 7 8 9 10; do wakes "wake $n after ap-run end"; done
silent "wake 11 after ap-run end" "$M" "$(input s1 "$over")"

rm -f "$T"/rc-* "$T"/err-*
B=$(run s1 start)
wait_in_background 1 "$(input s1 "$hour")"
wait_until 60 waiter_runs "$B" || fail "no hook waits for the second run"
WAITING+=("$(waiter "$B")")
run s2 alive "$B"
wait_until 60 ended 1 || fail "the hook still waits after another session took the run"
all_silent "another session took the run"

# The chat of the run ends (`/clear`): what comes next in that window is not woken.
rm -f "$T"/rc-* "$T"/err-*
wait_in_background 1 "$(input s2 "$hour")"
wait_until 60 waiter_runs "$B" || fail "no hook waits for the run of the session s2"
WAITING+=("$(waiter "$B")")
session_ends s1
waiter_runs "$B" || fail "the end of another session ended the wait"
session_ends s2
wait_until 60 ended 1 || fail "the hook still waits after its session ended"
all_silent "its session ended"
# A session that led two runs: the one that goes on is woken, also when the newer one is over, and
# the session's end ends the waits of both, however old.
N=$(run s2 start)
[[ $N > $B ]] || fail "the second run $N does not come after $B"
run s2 end "$N" >/dev/null
wakes "a limit of the run that goes on, beside a newer one that ended" s2
grep -qF "$B" "$T/err" || fail "with a newer run that ended, the words do not name the run that goes on: $(cat "$T/err")"
rm -f "$DIR/wakes-$B"
echo "1 1" | tee "$DIR/limit-$N" >"$DIR/limit-$B"
for f in "$DIR/session-$B" "$DIR/session-$N"; do backdate "$f" $((13 * 60)); done
session_ends s2
[ -z "$(ls "$DIR"/limit-* 2>/dev/null)" ] || fail "the end of the session left a wait: $(ls "$DIR"/limit-*)"
run s2 alive "$B"

# The program that starts the hook is stopped while the hook waits, and a new session's hook waits
# for a later end: the old one, at its next look, leaves the place to it. Claude Code gives the
# command of hooks.json to /bin/sh. Some shells (dash on Debian and Ubuntu) stay as the parent of the
# last command, and others become it: the third one here stays on every computer.
# shellcheck disable=SC2016 # that shell fills it in
printf '#!/bin/sh\neval "$2; :"\n' >"$T/staying-sh" && chmod +x "$T/staying-sh"
command=$(hook_entries StopFailure rate_limit | "$PY" -I -c 'import json, sys; print(json.loads(sys.stdin.readline())["command"])')
input s2 "$hour" >"$T/input"
for sh in /bin/sh dash "$T/staying-sh"; do
  command -v "$sh" >/dev/null || continue
  rm -f "$DIR/limit-$B"
  # shellcheck disable=SC2016 # the bash started here fills these in
  CLAUDE_PLUGIN_ROOT=$ROOT/plugins/ap AP_LIMIT_STEP_S=3 bash -c \
    'cd "$1" && { "$2" -c "$3" <"$4" 2>"$5" & } && exec sleep 300' _ "$M" "$sh" "$command" "$T/input" "$T/err-1" &
  claude=$!
  WAITING+=("$claude")
  wait_until 60 waiter_runs "$B" || fail "no hook waits, started by $sh"
  left_over=$(waiter "$B")
  WAITING+=("$left_over")
  kill "$claude"; wait "$claude" 2>/dev/null
  newer="$$ $((EPOCHSECONDS + 9000))"
  echo "$newer" >"$DIR/limit-$B"
  gone() { ! pid_runs "$left_over"; }
  wait_until 60 gone || fail "started by $sh, the hook still waits after the program that started it is gone"
  [ "$(cat "$DIR/limit-$B")" = "$newer" ] || fail "started by $sh, a hook whose program is gone took the place of the new one"
  [ -z "$(cat "$T/err-1")" ] || fail "started by $sh, a hook whose program is gone says: $(cat "$T/err-1")"
done

# --- hooks/hooks.json ---
out=$(hook_entries StopFailure rate_limit)
[[ $out == *'${CLAUDE_PLUGIN_ROOT}/bin/ap-limit-hook'* && $out == *'"asyncRewake": true'* ]] ||
  fail "hooks.json does not run ap-limit-hook in the background for a usage limit: $out"
[[ $out =~ \"timeout\":\ ([0-9]+) ]] && [ "${BASH_REMATCH[1]}" -gt $((24 * 3600 + 300)) ] ||
  fail "hooks.json stops ap-limit-hook before the longest wait: $out"
out=$(hook_entries SessionEnd "")
[[ $out == *'${CLAUDE_PLUGIN_ROOT}/bin/ap-limit-hook'* ]] || fail "hooks.json does not run ap-limit-hook at the end of a session: $out"

[ "$FAILED" = 0 ] && echo "ap-limit-hook: ok"
exit "$FAILED"
