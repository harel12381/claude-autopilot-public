#!/usr/bin/env bash
# The repository's own check: every script and test is valid bash (bash -n), shellcheck finds
# nothing (.shellcheckrc says which of its rules are off), and every test passes (tests/run.sh).
# Exit 0: all passed. Without shellcheck the rest still runs, and the last line says it did NOT run.
#
#   bash check.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 2
files=(check.sh plugins/ap/bin/* plugins/ap/lib/*.sh tests/*.sh)

for f in "${files[@]}"; do
  bash -n "$f" || { echo "check.sh: $f is not valid bash" >&2; exit 1; }
done
echo "check.sh: bash -n: ok (${#files[@]} files)"

not_run=
if command -v shellcheck >/dev/null; then
  shellcheck -x -s bash "${files[@]}" || { echo "check.sh: shellcheck found problems" >&2; exit 1; }
  echo "check.sh: shellcheck: ok"
else
  not_run=", but shellcheck did NOT run: install it (brew or apt install shellcheck) and check again"
fi

bash tests/run.sh || exit
echo "check.sh: passed$not_run"
