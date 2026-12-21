# shellcheck shell=bash
# Waits until GitHub says whether a pull request can merge. Loaded with `source`; it only defines
# a function.
#
# Right after a push (or a merge into its base), GitHub works out in the background whether a
# pull request can merge. Until then `gh pr view --json mergeable` says UNKNOWN, and `gh pr merge`
# can be refused with "the merge commit cannot be cleanly created", with no conflict at all. Only
# CONFLICTING is a real conflict.
#
# mergeable <who> <pr> [gh args...]: asks every AP_MERGEABLE_POLL_S seconds (5), at most
# AP_MERGEABLE_WAIT_S seconds (300), counted by the clock. 0 once GitHub says MERGEABLE; 1 on
# CONFLICTING, or when it never says, with a line on stderr that starts with "<who>: ". The gh args
# (`--repo o/n`) go to `gh pr view`.
mergeable() {
  local who=$1 pr=$2 limit=${AP_MERGEABLE_WAIT_S:-300} start=$SECONDS state
  shift 2
  while :; do
    state=$(gh pr view "$pr" "$@" --json mergeable --jq .mergeable) || state=
    case $state in
      MERGEABLE) return 0 ;;
      CONFLICTING)
        echo "$who: #$pr has a conflict with its base: nothing merged" >&2
        return 1 ;;
    esac
    if [ $((SECONDS - start)) -ge "$limit" ]; then
      echo "$who: GitHub still does not say whether #$pr can merge (${state:-no answer}) after $limit s: nothing merged" >&2
      return 1
    fi
    sleep "${AP_MERGEABLE_POLL_S:-5}"
  done
}
