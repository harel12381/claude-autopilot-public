#!/usr/bin/env bash
# Checks gh_list (plugins/ap/lib/gh-list.sh) with a fake gh that cuts a list at its --limit without a
# word, as gh does (one with a --search or a --label at 1000, whatever the --limit):
#   - a list of 900 comes whole, and nothing is said; an empty one prints nothing;
#   - a list longer than the limit, and a search or a label with more than 1000: what came is printed,
#     stderr names the list and says where it stops, and GH_LIST_CUT says it too;
#   - the filter reaches gh, and what it makes is printed as it is; a failed gh: exit 1, its words.
#
#   bash tests/gh-list-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin"
fail() { echo "gh-list-test: $*" >&2; exit 1; }

# The fake gh has a list of $FAKE_LENGTH numbers. It prints how long the list it gives is, then the
# numbers, one a line: what gh makes of the filter "length, (.[].number)".
cat >"$T/bin/gh" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$FAKE_DIR/call"
[ "${FAKE_LENGTH:-}" != fails ] || { echo "HTTP 502: bad gateway" >&2; exit 4; }
limit=30
[[ $* =~ --limit\ ([0-9]+) ]] && limit=${BASH_REMATCH[1]}
[[ $* =~ --(search|label) ]] && [ "$limit" -gt 1000 ] && limit=1000
n=$((FAKE_LENGTH < limit ? FAKE_LENGTH : limit))
echo "$n"
[ "$n" = 0 ] || seq "$n"
EOS
chmod +x "$T/bin/gh"
# shellcheck source=plugins/ap/lib/gh-list.sh
source "$ROOT/plugins/ap/lib/gh-list.sh" || fail "no lib/gh-list.sh"

list() { # length of the whole list, gh args...: $T/out, $T/err, rc
  local length=$1
  shift
  rc=0
  PATH="$T/bin:$PATH" FAKE_DIR="$T" FAKE_LENGTH=$length gh_list "the things" '.[].number' issue list "$@" --json number \
    >"$T/out" 2>"$T/err" || rc=$?
}
lines() { wc -l <"$T/out" | tr -d ' '; }

list 900 --state open
[ $rc = 0 ] && [ "$(lines)" = 900 ] && [ ! -s "$T/err" ] && [ -z "$GH_LIST_CUT" ] || fail "a list of 900: exit $rc, $(lines) lines: $(cat "$T/err")"
grep -q -- '--state open' "$T/call" && grep -qF -- '--jq length, (.[].number)' "$T/call" ||
  fail "gh did not get the arguments and the filter: $(cat "$T/call")"
list 0
[ $rc = 0 ] && [ ! -s "$T/out" ] && [ ! -s "$T/err" ] || fail "an empty list: exit $rc: $(cat "$T/out" "$T/err")"

list 99999
[ $rc = 0 ] && [ "$(lines)" = "$GH_LIST_MAX" ] || fail "a list that was cut: exit $rc, $(lines) lines"
grep -q "^the things: the list stops at $GH_LIST_MAX" "$T/err" && [[ $GH_LIST_CUT == "the list stops at $GH_LIST_MAX"* ]] ||
  fail "a list that was cut does not say so: $(cat "$T/err"), GH_LIST_CUT=$GH_LIST_CUT"
for filter in "--search created:>=2026-01-01" "--label type:bug"; do
  read -r -a words <<<"$filter"
  list 1200 "${words[@]}"
  [ $rc = 0 ] && [ "$(lines)" = 1000 ] || fail "$filter, cut: exit $rc, $(lines) lines"
  grep -q "^the things: the list stops at 1000" "$T/err" || fail "$filter, cut, does not say so: $(cat "$T/err")"
done

list fails
[ $rc = 1 ] && grep -q "HTTP 502" "$T/err" && [ ! -s "$T/out" ] || fail "a failed gh: exit $rc: $(cat "$T/out" "$T/err")"

echo "gh-list-test: ok"
