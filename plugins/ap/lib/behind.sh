# shellcheck shell=bash
# Whether a branch has every commit of the main branch. A branch that lacks one is behind: its
# check passed without what main got since, so that check is not the check of what main becomes
# when the branch merges (two branches that each pass alone can break main together). ap-check
# and ap-git-sync merge refuse a branch that is behind. Loaded with `source`; it only defines
# functions.

# has_main <who> <main> <tip>: 0 when HEAD has the commit <tip> (the last commit of the main
# branch <main> on origin); 1 when it does not, with a line on stderr that starts with "<who>: "
# and says how to bring the branch up to date. A <tip> this checkout has not fetched yet is not in
# HEAD either.
has_main() {
  local who=$1 main=$2 tip=$3 here n
  git merge-base --is-ancestor "$tip" HEAD 2>/dev/null && return 0
  here=$(git symbolic-ref -q --short HEAD || git rev-parse --short HEAD)
  if n=$(git rev-list --count "HEAD..$tip" 2>/dev/null); then
    [ "$n" = 1 ] && n="1 commit of origin/$main is not in it" || n="$n commits of origin/$main are not in it"
  else
    n="origin/$main has commits this checkout has not fetched"
  fi
  echo "$who: $here is behind $main ($n). Bring it up to date first: ap-git-sync fetch && git merge origin/$main, then run the check again" >&2
  return 1
}
