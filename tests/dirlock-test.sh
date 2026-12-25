#!/usr/bin/env bash
# Tests the folder lock (plugins/ap/lib/dirlock.sh) and the time of a file (plugins/ap/lib/portable.sh)
# with a fake `stat` (first on PATH) of each kind:
#   - GNU stat (Linux, Git Bash on Windows), where `stat -f` prints a text on the file system: the
#     lock's folder goes away while a waiting run asks for its time, and another run makes it again at
#     once. The waiting run goes on, and holds the lock when it is free;
#   - file_mtime gives the time of a file with GNU stat, BSD stat (macOS), GNU stat on a Mac and this
#     computer's own; the time now for a file that is gone;
#   - no other script chooses a form of stat by itself.
#
#   bash tests/dirlock-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# shellcheck source=plugins/ap/lib/portable.sh
source "$ROOT/plugins/ap/lib/portable.sh" # file_mtime
fail() { echo "dirlock-test: $*" >&2; exit 1; }
LOCK=$T/lock

# The time every fake gives a file that is there.
TIME=1700000000
mkdir "$T/gnu" "$T/bsd"
cat >"$T/gnu/stat" <<EOS
#!/usr/bin/env bash
if [ "\$1" = -f ]; then # GNU: about the file system; %m is one more file, which is not there
  printf '  File: "%s"\n    ID: 0 Namelen: 255 Type: ext2/ext3\n' "\$3"
  exit 1
fi
if [ "\$3" = "$LOCK" ] && [ ! -e "$T/raced" ]; then
  # The run that held the lock lets go of it now, and another one takes it.
  touch "$T/raced"
  rm -rf "$LOCK" && mkdir "$LOCK" && echo "$$ the next check" >"$LOCK/owner"
  exit 1
fi
[ -e "\$3" ] && echo $TIME
EOS
cat >"$T/bsd/stat" <<EOS
#!/usr/bin/env bash
[ "\$1" = -f ] || { echo "stat: illegal option -- c" >&2; exit 1; }
[ -e "\$3" ] && echo $TIME
EOS
chmod +x "$T/gnu/stat" "$T/bsd/stat"

# As ap-check waits for the lock of the heavy steps.
mkdir "$LOCK" && echo "$$ the first check" >"$LOCK/owner"
OSTYPE=linux-gnu PATH="$T/gnu:$PATH" bash -c 'set -euo pipefail
  source "$1"
  dirlock_take "$2" "this check" 0 0.1 "waiting for"
  echo "holds it: $(cut -d" " -f2- "$2/owner")"' _ "$ROOT/plugins/ap/lib/dirlock.sh" "$LOCK" >"$T/out" 2>&1 &
waiter=$!
raced() { [ -e "$T/raced" ] && [ -s "$LOCK/owner" ]; }
wait_until 60 raced || fail "the waiting run never asked for the lock's time: $(cat "$T/out")"
# The next check has ended too (in one step: the waiting run looks at the folder all the time).
mv "$LOCK" "$T/ended"
wait "$waiter" || fail "a run that waits stopped when the lock was let go and taken again: $(cat "$T/out")"
grep -qx "holds it: this check" "$T/out" || fail "the waiting run does not hold the lock: $(cat "$T/out")"

mtime() { # a system as in $OSTYPE, a folder to put first on PATH, path: what file_mtime gives there
  OSTYPE=$1 PATH="$2:$PATH" bash -c 'set -euo pipefail; source "$1"; file_mtime "$2"' _ "$ROOT/plugins/ap/lib/portable.sh" "$3"
}
touch "$T/file"
for on in "linux-gnu gnu" "msys gnu" "darwin27 bsd" "darwin27 gnu" "$OSTYPE ."; do
  read -r system kind <<<"$on"
  if [ "$kind" != . ]; then
    time=$(mtime "$system" "$T/$kind" "$T/file")
    [ "$time" = $TIME ] || fail "$system, $kind stat: a file's time is '$time', not $TIME"
  fi
  gone=$(mtime "$system" "$T/$kind" "$T/gone")
  [[ $gone =~ ^[0-9]+$ ]] && [ $((EPOCHSECONDS - gone)) -lt 60 ] || fail "$system, $kind stat: a file that is gone: '$gone', not the time now"
done
backdate "$T/file" 60
age=$((EPOCHSECONDS - $(file_mtime "$T/file")))
[ $((age / 60)) = 60 ] || fail "this computer's stat: a file of 60 minutes ago is $age s old"

stray=$(cd "$ROOT/plugins/ap" && grep -nE '(^|[^a-z_-])stat -' bin/* lib/*.sh | grep -vE '^lib/portable\.sh:|^[^:]+:[0-9]+: *#')
[ -z "$stray" ] || fail "stat outside lib/portable.sh (file_mtime): $stray"

echo "dirlock-test: ok"
