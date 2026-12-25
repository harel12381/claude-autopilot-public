# shellcheck shell=bash
# What every test shares. Loaded with `source` by the test files.
#   - BIN: the plugin's bin/ folder, put first on PATH, so the tests run the scripts by their names
#     as the skills do (this also checks that each script finds its lib/ from its real path);
#   - wait_until (lib/wait.sh) and pid_runs (lib/proc-tree.sh);
#   - backdate <file> <minutes>: sets the file's time that many minutes back, with GNU or BSD tools;
#   - g: git with a user and plain line endings, for the throwaway repositories;
#   - add_origin <checkout>: a throwaway bare repository as its origin, where ap-claim keeps claims;
#   - PY: the Python 3 that runs here (on Windows, python3 can be a stub that only offers to install it);
#   - hook_entries <event> <matcher>: the plugin's hooks for it (hooks/hooks.json), one per line, as JSON;
#   - long_list <n>: a list of n open issues as gh prints it, the newest (#n) first;
#   - comments <n> <text>...: n comments of an issue as gh prints them, the last ones with these texts;
#   - AP_CLAIM_USER and AP_CLAIM_COMPUTER: who the tests are, so ap-claim never asks gh.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BIN=$ROOT/plugins/ap/bin
export PATH="$BIN:$PATH"
export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 AP_CLAIM_USER=tester AP_CLAIM_COMPUTER=test-pc
# shellcheck source=plugins/ap/lib/wait.sh
source "$ROOT/plugins/ap/lib/wait.sh"
# shellcheck source=plugins/ap/lib/proc-tree.sh
source "$ROOT/plugins/ap/lib/proc-tree.sh"

PY=
for p in python3 python; do
  if "$p" -c 'import sys' >/dev/null 2>&1; then PY=$p; break; fi
done
[ -n "$PY" ] || { echo "tests: they need Python 3 (python3 or python), and neither runs here" >&2; exit 2; }

hook_entries() {
  "$PY" -I -c 'import json, sys
for e in json.load(open(sys.argv[1]))["hooks"][sys.argv[2]]:
    if e.get("matcher", "") == sys.argv[3]: print(*map(json.dumps, e["hooks"]), sep="\n")' "$ROOT/plugins/ap/hooks/hooks.json" "$1" "$2" 2>&1
}

long_list() { # n: every field a list of the scripts asks for that the reader cannot do without
  "$PY" -I -c 'import json, sys
print(json.dumps([{"number": n, "title": "Issue %d" % n, "labels": [], "comments": [], "headRefName": "x"}
                  for n in range(int(sys.argv[1]), 0, -1)]))' "$1"
}

comments() {
  "$PY" -I -c 'import json, sys
last = sys.argv[2:]
print(json.dumps([{"body": b} for b in ["A comment."] * (int(sys.argv[1]) - len(last)) + last]))' "$@"
}

backdate() { # file, minutes ago
  local t=$((EPOCHSECONDS - $2 * 60))
  touch -d "@$t" "$1" 2>/dev/null || touch -t "$(date -r "$t" +%Y%m%d%H%M.%S)" "$1"
}

g() { git -c user.name=t -c user.email=t@t -c core.autocrlf=false -c advice.detachedHead=false "$@"; }

add_origin() { # checkout: a bare repository next to it is its origin
  g init -q --bare "$1.origin.git" && g -C "$1" remote add origin "$1.origin.git"
}

# write_config <main checkout> <json>: the project's .claude/ap.json
write_config() {
  mkdir -p "$1/.claude"
  printf '%s\n' "$2" >"$1/.claude/ap.json"
}
