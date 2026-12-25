#!/usr/bin/env bash
# Checks gh_json_list (plugins/ap/lib/gh-comments.sh) with a fake gh that gives the first 100
# comments of each issue in a list without a word, as gh does (fake-gh-list.py):
#   - every issue comes, in the order of the list, with all its comments: the ones that came with
#     100 are read again, with the same repository and fields, and no other one is;
#   - a list of pull requests reads them again as pull requests; one with no comments asked, and an
#     empty one, are printed as they are;
#   - a list that was cut: what came is printed, and stderr and GH_LIST_CUT say it;
#   - gh fails, for the list or for one issue: exit 1, its words on stderr; no --repo or no --json (in
#     another form too), which an issue read again needs: exit 1 at once, not at the first long issue.
#
#   bash tests/gh-comments-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/gh"
fail() { echo "gh-comments-test: $*" >&2; exit 1; }

cat >"$T/bin/gh" <<EOS
#!/usr/bin/env bash
echo "\$*" >>"$T/calls"
[ "\${FAKE_FAILS:-}" != "\$2" ] || { echo "HTTP 502: bad gateway" >&2; exit 1; }
exec "$PY" -I "$ROOT/tests/fake-gh-list.py" "$T/gh/list.json" "\$@"
EOS
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"
# shellcheck source=plugins/ap/lib/gh-comments.sh
source "$ROOT/plugins/ap/lib/gh-comments.sh" || fail "no lib/gh-comments.sh"

list() { # gh args...: $T/out, $T/err, rc, and GH_LIST_CUT
  : >"$T/calls"
  rc=0
  gh_json_list "the things" "$@" >"$T/out" 2>"$T/err" || rc=$?
}
lengths() { # each issue that came, as <number>:<how many comments>:<the last one>
  "$PY" -I -c 'import json, sys
print(*("%d:%d:%s" % (i["number"], len(i["comments"]), i["comments"][-1]["body"]) for i in json.load(sys.stdin)))' <"$T/out"
}

{
  sep='['
  for n in 99 100 117 1; do
    printf '%s{"number":%s,"title":"Issue","comments":%s}' "$sep" "$n" "$(comments "$n" "the last of $n")"
    sep=,
  done
  echo ']'
} >"$T/gh/list.json"
want="99:99:the last of 99 100:100:the last of 100 117:117:the last of 117 1:1:the last of 1"
list issue list --repo o/n --state open --json number,comments
[ $rc = 0 ] && [ "$(lengths)" = "$want" ] || fail "exit $rc, $(lengths), not $want: $(cat "$T/err")"
[ ! -s "$T/err" ] && [ -z "$GH_LIST_CUT" ] || fail "a whole list says something: $(cat "$T/err") $GH_LIST_CUT"
again=$(tail -n +2 "$T/calls")
[ "$again" = $'issue view 100 --repo o/n --json number,comments\nissue view 117 --repo o/n --json number,comments' ] ||
  fail "read again: $again"
list pr list --state open --json number,comments --repo o/n
[ $rc = 0 ] && [ "$(lengths)" = "$want" ] && grep -qx "pr view 117 --json number,comments --repo o/n" "$T/calls" ||
  fail "pull requests: exit $rc: $(cat "$T/calls" "$T/err")"

FAKE_FAILS=view list issue list --repo o/n --json number,comments
[ $rc = 1 ] && grep -q "HTTP 502" "$T/err" || fail "gh failed for one issue: exit $rc: $(cat "$T/err")"
FAKE_FAILS=list list issue list --repo o/n --json number,comments
[ $rc = 1 ] && grep -q "HTTP 502" "$T/err" && [ ! -s "$T/out" ] || fail "gh failed for the list: exit $rc: $(cat "$T/out" "$T/err")"
for args in "--json number,comments" "--repo o/n" "-R o/n --json number,comments"; do
  read -ra words <<<"$args"
  list issue list "${words[@]}"
  [ $rc = 1 ] && grep -q "needs --repo <r> and --json <f>" "$T/err" && [ ! -s "$T/calls" ] || fail "$args: exit $rc: $(cat "$T/err" "$T/calls")"
done

printf '%s\n' '[{"number":2,"title":"a\nb {x}"},{"number":1,"title":"[y]"}]' >"$T/gh/list.json"
list issue list --repo o/n --json number,title
[ $rc = 0 ] && [ "$("$PY" -I -c 'import json, sys; print(json.load(sys.stdin) == json.load(open(sys.argv[1])))' "$T/gh/list.json" <"$T/out")" = True ] ||
  fail "a list with no comments: exit $rc: $(cat "$T/out" "$T/err")"
rm "$T/gh/list.json"
list issue list --repo o/n --json number,comments
[ $rc = 0 ] && [ "$(cat "$T/out")" = "[]" ] || fail "an empty list: exit $rc: $(cat "$T/out" "$T/err")"

long_list 1200 >"$T/gh/list.json"
list issue list --repo o/n --label type:bug --json number,comments
[ $rc = 0 ] && [ "$(grep -o '"number"' "$T/out" | wc -l | tr -d ' ')" = 1000 ] || fail "a list that was cut: exit $rc"
grep -q "^the things: the list stops at 1000" "$T/err" && [[ $GH_LIST_CUT == "the list stops at 1000"* ]] ||
  fail "a list that was cut does not say so: $(cat "$T/err"), GH_LIST_CUT=$GH_LIST_CUT"

echo "gh-comments-test: ok"
