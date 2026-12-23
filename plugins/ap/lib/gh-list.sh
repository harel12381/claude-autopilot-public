# shellcheck shell=bash
# The one way a script reads a list from GitHub. `gh ... list` stops at its --limit (30 when it has
# none) without a word, so a list that was cut looks complete. gh_list asks for far more than a
# project has, and says so when even that may not be all. Loaded with `source`; it only defines
# functions.
GH_LIST_MAX=5000
# GitHub's search gives no more than this, whatever the --limit. gh asks the search for a list with
# --search, --label and a few other filters, so a list of just this length may be cut.
GH_SEARCH_MAX=1000

# gh_list <name> <gh args...>: a `gh ... list` with --json and maybe one --jq filter, never a
# --limit: gh_list gives it. Prints what gh prints. Exit 0: the whole list; 3: it may have been cut:
# what came is printed, and the last line on stderr says so ("<name>: the list stops at ..."); 1: gh
# failed, with its words on stderr.
gh_list() {
  local name=$1 filter=. args=() out count
  shift
  while [ $# -gt 0 ]; do
    case $1 in
      --jq) filter=$2; shift ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  # gh prints how long the list is on the first line, then what the filter makes of it.
  out=$(gh "${args[@]}" --limit "$GH_LIST_MAX" --jq "length, ($filter)") || return 1
  count=${out%%$'\n'*}
  [ "$out" = "$count" ] || printf '%s\n' "${out#*$'\n'}"
  if [ "$count" -ge "$GH_LIST_MAX" ] || [ "$count" -eq "$GH_SEARCH_MAX" ]; then
    echo "$name: the list stops at $count, and GitHub may have more" >&2
    return 3
  fi
}
