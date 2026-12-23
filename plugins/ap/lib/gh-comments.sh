# shellcheck shell=bash
# A list from GitHub as JSON, with all the comments of each issue. `gh ... list --json comments`
# gives the first 100 comments of each one without a word, so the last ones of a long issue are
# missing. Loaded with `source`; it only defines functions.
# shellcheck source=plugins/ap/lib/gh-list.sh
source "$(dirname "${BASH_SOURCE[0]}")/gh-list.sh" # gh_list, GH_LIST_CUT

# What gh_list makes of the list: one line for each issue, its JSON, or its number alone when it came
# with 100 comments (it may have more). An issue read without its comments has none here.
GH_ROWS='.[] | if (.comments | length) < 100 then . else .number end'

# gh_json_list <name> <gh args...>: gh_list with no filter. Each issue that came with 100 comments is
# read again with `gh issue view` (`gh pr view` in a list of pull requests), which gives them all.
# Exit 1: gh failed, with its words on stderr.
gh_json_list() {
  local out rows row i view=() sep=
  # The last line has GH_LIST_CUT, which is set inside $( ) alone.
  out=$(gh_list "$1" "$GH_ROWS" "${@:2}" && echo "cut:$GH_LIST_CUT") || return 1
  mapfile -t rows <<<"$out"
  GH_LIST_CUT=${rows[-1]#cut:}
  unset 'rows[-1]'
  for ((i = 4; i < $#; i++)); do # the same repository and fields for the issues read again
    case ${!i} in --repo | --json) view+=("${@:i:2}") ;; esac
  done
  printf '['
  for row in "${rows[@]}"; do
    [[ $row == '{'* ]] || row=$(gh "$2" view "$row" "${view[@]}") || return 1
    printf '%s%s' "$sep" "$row"
    sep=,
  done
  printf ']\n'
}
