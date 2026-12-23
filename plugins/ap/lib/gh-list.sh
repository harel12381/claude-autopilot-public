# shellcheck shell=bash
# The one way a script reads a list from GitHub. `gh ... list` stops at its --limit (30 when it has
# none) without a word, so a list that was cut looks complete. gh_list asks for far more than a
# project has, and says so when even that may not be all. Loaded with `source`; it only defines
# functions. GoGo's scripts have a copy (scripts/lib/gh-list.sh of harel12381/gogo): keep the two the same.
GH_LIST_MAX=5000
# GitHub's search gives no more than this, whatever the --limit. gh asks the search for a list with
# --search, --label and a few other filters, so a list of just this length may be cut.
GH_SEARCH_MAX=1000

# gh_list <name> <jq filter> <gh args...>: a `gh ... list` with --json, and no --jq or --limit: gh_list
# gives them. Prints what the filter makes of the list (`.`: the list). When it may have been cut, what
# came is printed, stderr says "<name>: the list stops at ...", and GH_LIST_CUT has those words
# without the name (else it is empty; a call inside $( ) sets it only in there, so its caller has
# stderr alone). Exit 1: gh failed, with its words on stderr.
gh_list() {
  local out count
  GH_LIST_CUT=
  # gh prints how long the list is on the first line, then what the filter makes of it.
  out=$(gh "${@:3}" --limit "$GH_LIST_MAX" --jq "length, ($2)") || return 1
  count=${out%%$'\n'*}
  [ "$out" = "$count" ] || printf '%s\n' "${out#*$'\n'}"
  if [ "$count" -ge "$GH_LIST_MAX" ] || [ "$count" -eq "$GH_SEARCH_MAX" ]; then
    GH_LIST_CUT="the list stops at $count, and GitHub may have more"
    echo "$1: $GH_LIST_CUT" >&2
  fi
}
