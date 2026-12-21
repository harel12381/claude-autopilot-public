# shellcheck shell=bash
# The squash merge of a pull request, once GitHub says it can merge. Loaded with `source`; it only
# defines functions. ap-git-sync merge and ap-batch merge use it.
#
# Right after a push (or a merge into its base), GitHub works out in the background whether a
# pull request can merge. Until then `gh pr view --json mergeable` says UNKNOWN, and `gh pr merge`
# can be refused with "the merge commit cannot be cleanly created", with no conflict at all. Only
# CONFLICTING is a real conflict. Right after a push, GitHub can also still give the answer of the
# commit before: so an answer counts only when GitHub's last commit of the pull request is the
# one to merge. While GitHub works out the merge after another one into the base, it can refuse
# with "Base branch was modified": then pr_merge waits and tries again.

# mergeable <who> <pr> <commit> [gh args...]: asks every AP_MERGEABLE_POLL_S seconds (5), at most
# AP_MERGEABLE_WAIT_S seconds (300), counted by the clock. 0 once GitHub says MERGEABLE for that
# commit; 1, with a line on stderr that starts with "<who>: ", when the pull request is not open,
# has a conflict, GitHub never says, or `gh pr view` fails 3 times in a row (its words are above
# that line). The gh args (`--repo o/n`) go to `gh pr view`.
mergeable() {
  local who=$1 pr=$2 commit=$3 limit=${AP_MERGEABLE_WAIT_S:-300} start=$SECONDS answer state can head why errors=0
  shift 3
  while :; do
    if answer=$(gh pr view "$pr" "$@" --json state,mergeable,headRefOid --jq '"\(.state) \(.mergeable) \(.headRefOid)"'); then
      errors=0
      read -r state can head <<<"$answer"
      if [ "$state" != OPEN ]; then
        echo "$who: #$pr is ${state:-not found}, not open: nothing merged" >&2
        return 1
      fi
      why=$can
      [ "$head" = "$commit" ] || why="the answer of $head, not of $commit" can=
      case $can in
        MERGEABLE) return 0 ;;
        CONFLICTING)
          echo "$who: #$pr has a conflict with its base: nothing merged" >&2
          return 1 ;;
      esac
    elif [ $((errors += 1)) -ge 3 ]; then
      echo "$who: gh pr view #$pr failed 3 times in a row (its words are above): nothing merged" >&2
      return 1
    else
      why="no answer"
    fi
    if [ $((SECONDS - start)) -ge "$limit" ]; then
      echo "$who: GitHub still does not say whether #$pr can merge ($why) after $limit s: nothing merged" >&2
      return 1
    fi
    sleep "${AP_MERGEABLE_POLL_S:-5}"
  done
}

# pr_merge <who> <pr> <commit> [gh args...]: `gh pr merge --squash --match-head-commit <commit>`
# once mergeable says yes; GitHub refuses it when the pull request's last commit is not that one.
# "Base branch was modified" is tried again, 3 tries in all. 0 merged (gh's words, if any, on
# stdout); 1 not merged (the reason on stderr).
pr_merge() {
  local who=$1 pr=$2 commit=$3 try out
  shift 3
  for ((try = 1; ; try++)); do
    mergeable "$who" "$pr" "$commit" "$@" || return 1
    out=$(gh pr merge "$pr" "$@" --squash --match-head-commit "$commit" 2>&1) && { [ -z "$out" ] || echo "$out"; return 0; }
    echo "$out" >&2
    [[ $out == *"Base branch was modified"* ]] && [ "$try" -lt 3 ] || return 1
    sleep "${AP_MERGEABLE_POLL_S:-5}"
  done
}
