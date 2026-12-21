#!/usr/bin/env bash
# Tests that ap-check refuses a branch behind origin/<main> (lib/behind.sh), in a throwaway
# repository (tests/check-fake.sh) with an origin:
#   - a branch that has every commit of origin/main is checked;
#   - main moves on origin: the check of every part on the branch exits 3, says how to bring it up
#     to date, and runs no step; --list still works;
#   - a named part, a detached HEAD (ap-check-branch, ap-batch) and main itself are checked as they
#     are;
#   - once origin/main is merged in, the branch is checked again.
#
#   bash tests/check-behind-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
# shellcheck source=tests/check-fake.sh
source "$(dirname "$0")/check-fake.sh"

add_origin "$R" && g -C "$R" push -q origin main && g -C "$R" fetch -q origin || exit 1
g -C "$R" switch -q -c fix/1-a && echo y >"$R/a/code" && g -C "$R" commit -qam mine || exit 1

begin; check a; wait
[ "$(rc a)" = 0 ] || fail "a branch that has origin/main was not checked: $(out a)"

# Main moves on origin (another branch merged); this checkout fetches it.
g -C "$R" switch -q main && echo y >"$R/b/code" && g -C "$R" commit -qam other && g -C "$R" push -q origin main &&
  g -C "$R" reset -q --hard HEAD~1 && g -C "$R" switch -q fix/1-a && g -C "$R" fetch -q origin || exit 1
begin; check b --force; wait
[ "$(rc b)" = 3 ] || fail "the check of a branch behind origin/main did not exit 3: $(rc b), $(out b)"
grep -qF "ap-check: fix/1-a is behind main (1 commit of origin/main is not in it)" "$T/b.out" &&
  grep -qF "git merge origin/main" "$T/b.out" || fail "the refusal does not say why and what to do: $(out b)"
[ -s "$EV" ] && fail "a step ran on a branch behind origin/main: $(cat "$EV")"
(cd "$R" && ap-check --list) >"$T/x" 2>&1 || fail "--list on a branch behind origin/main failed: $(cat "$T/x")"

# A named part is checked as it is (a failure fixed part by part).
begin; check c --force a; wait
[ "$(rc c)" = 0 ] && ran a/light || fail "a named part on a branch behind origin/main was not checked: $(out c)"

# A detached HEAD: the trees of ap-check-branch and ap-batch.
g -C "$R" switch -q --detach || exit 1
begin; check d --force; wait
[ "$(rc d)" = 0 ] || fail "a detached HEAD behind origin/main was not checked: $(out d)"

# Main itself, even when this copy of it is behind origin/main (ap-deploy pulls first).
g -C "$R" switch -q main || exit 1
begin; check e --force; wait
[ "$(rc e)" = 0 ] || fail "main was not checked: $(out e)"

# Up to date again: origin/main merged in.
g -C "$R" switch -q fix/1-a && g -C "$R" merge -q --no-edit origin/main || exit 1
begin; check f; wait
[ "$(rc f)" = 0 ] || fail "a branch with origin/main merged in was not checked: $(out f)"

passed_all
