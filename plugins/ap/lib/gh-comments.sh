# shellcheck shell=bash
# A list from GitHub as JSON, with all the comments of each issue. `gh ... list --json comments`
# gives the first 100 comments of each one without a word, so the last ones of a long issue are
# missing. Loaded with `source`; it only defines functions.
# shellcheck source=plugins/ap/lib/gh-list.sh
source "${BASH_SOURCE[0]%/*}/gh-list.sh" # gh_list, GH_LIST_CUT

# gh_json_list <name> <gh args...>: gh_list with no filter; the args have `--repo <r>` and `--json <f>`.
# Each issue that came with 100 comments is read again with `gh issue view` (`gh pr view` in a list of
# pull requests), which gives them all. Exit 1: gh failed, with its words on stderr.
gh_json_list() {
  local out rows i same=()
  for ((i = 4; i < $#; i++)); do
    case ${!i} in --repo | --json) same+=("${@:i:2}") ;; esac
  done
  [ ${#same[@]} = 4 ] || { echo "$1: gh_json_list needs --repo <r> and --json <f>" >&2; return 1; }
  # A line for each issue, its JSON, or its number alone when there may be more comments; then
  # GH_LIST_CUT, which is set inside $( ) alone.
  out=$(gh_list "$1" '.[] | if (.comments | length) < 100 then . else .number end' "${@:2}" &&
    echo "cut:$GH_LIST_CUT") || return 1
  mapfile -t rows <<<"$out"
  GH_LIST_CUT=${rows[-1]#cut:}
  unset 'rows[-1]'
  for i in "${!rows[@]}"; do
    [[ ${rows[i]} == '{'* ]] || rows[i]=$(gh "$2" view "${rows[i]}" "${same[@]}") || return 1
  done
  local IFS=,
  printf '[%s]\n' "${rows[*]}"
}
