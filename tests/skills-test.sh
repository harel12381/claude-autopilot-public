#!/usr/bin/env bash
# Checks the skills that only point to a part of another skill, so each rule lives in one place:
#   - every stop skill (stop, stopnow, stop-in, stop-after) and every kind skill (bugs, features,
#     tests, chores) names a file and a part of it (`the part "<heading>" of `<file>``), and the
#     file has a heading that is that part;
#   - they all run the run's steps, so their `allowed-tools` line is the same as `run`'s;
#   - every script an `allowed-tools` line names (`Bash(ap-<name>:*)`) is in bin/;
#   - status and plan only read: their `allowed-tools` runs ap-status (plan: ap-list) and has no
#     tool that writes, starts an agent, or runs gh, git, ap-run or ap-schedule itself;
#   - the run's list lives in one place: run's step 2 and plan both build it with ap-list;
#   - schedule (its scheduled session does the run) allows every tool of run, and ap-schedule;
#   - work does the run's steps with the owner there: it allows every tool of run and
#     AskUserQuestion, its pointers name headings that are there, it starts its helpers with
#     `--here`, and the words it and briefs/here.md use between manager and helper are the same;
#   - quick starts no agent, and opens its issue only after the list is done;
#   - the command table of README.md lists every skill folder (`/ap:<name>`);
#   - every `<WORD>` of a brief is named in CONTRACT.md (brief-test checks that ap-brief fills
#     each in), `<BOARD>` stands alone on its line (ap-brief drops the line when there is no board), and
#     no brief writes `#<LIST>` (its value has the `#` already);
#   - the labels table of setup has the same names as the label list of CONTRACT.md;
#   - qa, phone-check and bug-reports each check their part in .claude/ap.json and say when it is
#     off; the run does the QA sweep only with at most one helper running, and the reports before
#     its planner; bug-reports starts its judges side by side, at most 5, only as the read-only
#     ap:reader agent, whose tools are Read, Grep and Glob and nothing more;
#   - the .claude/ap.json examples of CONTRACT.md and setup have the same top-level keys, and run's
#     settings table names merge_batch, queue_per_slot and hooks.preflight;
#   - every `ap-run <command>` and `ap-batch <command>` that run and the briefs name is a command
#     of that script (its usage line);
#   - a list from GitHub is read whole (CONTRACT.md, "A list from GitHub"): no script runs `gh ...
#     list` but through gh_list, and each one in a skill, a brief or a doc has the limit; none asks
#     for the comments but through gh_json_list;
#   - each helper holds one issue: no brief, run or CONTRACT.md tells a helper to take a second
#     issue (`QUEUE #`, `GO ON with`, `Your queue:`, `working #`), and run gives a queued issue
#     to a fresh helper.
#
#   bash tests/skills-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh" # ROOT, PY
PLUGIN=$ROOT/plugins/ap
SKILLS=$PLUGIN/skills
FAILED=0
fail() { echo "skills-test: $*" >&2; FAILED=1; }
tools() { grep -m1 '^allowed-tools:' "$1"; }

run_tools=$(tools "$SKILLS/run/SKILL.md") || { echo "skills-test: run has no allowed-tools line" >&2; exit 1; }

check_pointers() { # skill: each `the part "<heading>" of `<file>`` it names, maybe over two lines, is there
  local s=$1 f=$SKILLS/$1/SKILL.md pointers p part file
  pointers=$(tr -s '\n ' '  ' <"$f" | grep -oE 'the part "[^"]+" of `[^`]+`' || true)
  [ -n "$pointers" ] || fail "$s points to no part of another file"
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    part=$(sed -E 's/the part "([^"]+)".*/\1/' <<<"$p")
    file=$(sed -E 's/.*`([^`]+)`/\1/' <<<"$p")
    file=${file//'${CLAUDE_PLUGIN_ROOT}'/$PLUGIN}
    [ -f "$file" ] || { fail "$s points to $file, which is not there"; continue; }
    # A heading that is the part, or starts with it and a space.
    awk -v p="$part" 'sub(/^#+ /, "") && ($0 == p || index($0, p " ") == 1) { f = 1 } END { exit !f }' "$file" ||
      fail "$s points to the part \"$part\" of $file, which has no such heading"
  done <<<"$pointers"
}

for s in stop stopnow stop-in stop-after bugs features tests chores; do
  f=$SKILLS/$s/SKILL.md
  [ -f "$f" ] || { fail "no skill $s ($f)"; continue; }
  check_pointers "$s"
  [ "$(tools "$f")" = "$run_tools" ] || fail "$s does not allow the same tools as run"
done

for f in "$SKILLS"/*/SKILL.md; do
  for script in $(tools "$f" | grep -oE 'Bash\(ap-[a-z-]+' | cut -c6-); do
    [ -x "$PLUGIN/bin/$script" ] || fail "$(basename "$(dirname "$f")") allows $script, which is not in bin/"
  done
done

for s in status:ap-status plan:ap-list; do
  read_tools=$(tools "$SKILLS/${s%%:*}/SKILL.md") || { fail "${s%%:*} has no allowed-tools line"; continue; }
  [[ $read_tools == *"Bash(${s#*:}:*)"* ]] || fail "${s%%:*} does not allow ${s#*:}"
  for t in Write Edit NotebookEdit Agent SendMessage TaskStop 'Bash(ap-notify' 'Bash(ap-git-sync' 'Bash(ap-deploy' \
    'Bash(ap-run' 'Bash(ap-schedule' 'Bash(gh:' 'Bash(git:'; do
    [[ $read_tools != *"$t"* ]] || fail "${s%%:*} only reads, but allows $t"
  done
done

# The run's list is built in one place: run's step 2 and plan both take it from ap-list.
grep -q '^ap-list ' < <(sed -n '/^## 2. The list/,/^## /p' "$SKILLS/run/SKILL.md") ||
  fail "run's step 2 does not build the list with ap-list"
grep -q '^ap-list --json' "$SKILLS/plan/SKILL.md" || fail "plan does not build the list with ap-list --json"

# The scheduled session runs the run's steps: schedule allows every tool of run, and ap-schedule.
schedule_tools=$(tools "$SKILLS/schedule/SKILL.md") || fail "schedule has no allowed-tools line"
read -r -a run_list <<<"${run_tools#allowed-tools: }"
for t in "${run_list[@]%,}"; do
  [[ " ${schedule_tools//,/} " == *" $t "* ]] || fail "schedule runs the run, but does not allow $t"
done
[[ $schedule_tools == *"Bash(ap-schedule:*)"* ]] || fail "schedule does not allow ap-schedule"

# work: the run's steps, with the owner there.
check_pointers work
work_tools=$(tools "$SKILLS/work/SKILL.md") || fail "work has no allowed-tools line"
[ "$work_tools" = "$run_tools, AskUserQuestion" ] || fail "work does not allow the tools of run and AskUserQuestion"
for h in "0. The project's settings" "1. Before the first helper" "2. The list" "3. The run issue" \
  "3a. New reports from users" "3b. The planner" "4. One issue at a time"; do
  grep -qF "\"$h\"" "$SKILLS/work/SKILL.md" || fail "work does not say what becomes of run's \"$h\""
  grep -qF "## $h" "$SKILLS/run/SKILL.md" || fail "work names run's part \"$h\", which is not there"
done
grep -q 'ap-brief helper --here' "$SKILLS/work/SKILL.md" || fail "work does not start its helpers with --here"
for w in '`ask #<' '`ANSWER: <' '`NO ANSWER`'; do
  for f in "$SKILLS/work/SKILL.md" "$PLUGIN/briefs/here.md" "$ROOT/CONTRACT.md"; do
    grep -qF -- "$w" "$f" || fail "$(basename "$(dirname "$f")")/$(basename "$f") does not name $w"
  done
done

# quick: one session, and nothing on GitHub before the list is done.
[[ $(tools "$SKILLS/quick/SKILL.md") != *Agent* ]] || fail "quick starts agents"
sed -n '/^## 1. Start/,/^## 3. The end/p' "$SKILLS/quick/SKILL.md" | grep -nE 'gh (issue|pr) ' &&
  fail "quick writes on GitHub before the end of the list"

# README's command table: the rows that start with | and name a command.
table=$(grep -E '^\| `/ap:' "$ROOT/README.md" || true)
for d in "$SKILLS"/*/; do
  s=$(basename "$d")
  grep -qE "\`/ap:$s( [^\`]*)?\`" <<<"$table" || fail "README's command table does not list /ap:$s"
done

# The briefs' fill-in words.
contract_briefs=$(sed -n '/^## The briefs/,/^## /p' "$ROOT/CONTRACT.md")
for b in "$PLUGIN"/briefs/*.md; do
  name=$(basename "$b")
  # Two letters or more: one-letter words (<M>) are the agent's own, not the manager's.
  while read -r w; do
    grep -qF -- "\`$w\`" <<<"$contract_briefs" || fail "$name uses $w, which CONTRACT.md does not name"
  done < <(grep -oE '<[A-Z][A-Z_]+>' "$b" | sort -u)
  if grep -qvx '<BOARD>' < <(grep '<BOARD>' "$b"); then
    fail "$name has <BOARD> inside a line; it must stand alone on its own line"
  fi
  grep -q '#<LIST>' "$b" && fail "$name writes #<LIST>; <LIST> has its # already"
done

# The settings: the top-level keys of the .claude/ap.json examples in CONTRACT.md and in setup.
example_keys() { # file, heading: the top-level keys of the first ```json block after the heading
  sed -n "/^## $2/,\$p" "$1" | sed -n '/^```json/,/^```$/p' | sed '1d;/^```$/,$d' |
    "$PY" -I -c 'import json, sys; print("\n".join(sorted(json.load(sys.stdin))))' 2>&1 ||
    echo "no JSON example after '$2' in $1"
}
contract_keys=$(example_keys "$ROOT/CONTRACT.md" "The project's settings")
setup_keys=$(example_keys "$SKILLS/setup/SKILL.md" "The project's settings")
[ "$contract_keys" = "$setup_keys" ] ||
  fail "the keys of the ap.json examples in CONTRACT.md and setup differ: $(diff <(echo "$contract_keys") <(echo "$setup_keys") | grep -E '^[<>]' | tr '\n' ' ')"
for k in merge_batch queue_per_slot hooks.preflight; do
  grep -q "^| \`$k\` |" < <(sed -n '/^## 0\./,/^## /p' "$SKILLS/run/SKILL.md") || fail "run's settings table does not name $k"
done

# Every command of ap-run and ap-batch that run and the briefs name is one the script has (its
# usage line).
for script in ap-run ap-batch; do
  usage=$(cd "$ROOT" && bash "$PLUGIN/bin/$script" 2>&1 >/dev/null </dev/null | tr -d '\n' || true)
  while read -r c; do
    [[ $usage =~ (^|[ |])$c( |$) ]] || fail "run or a brief names \`$script $c\`, which is not a command of $script ($usage)"
  done < <(cat "$SKILLS/run/SKILL.md" "$PLUGIN"/briefs/*.md | grep -oE "\`$script [a-z-]+" | cut -d' ' -f2 | sort -u)
done

# A list from GitHub: gh stops at its --limit without a word.
# shellcheck source=plugins/ap/lib/gh-list.sh
source "$PLUGIN/lib/gh-list.sh" # GH_LIST_MAX
raw=$(cd "$PLUGIN" && grep -nE '(^|[^a-z_-])gh_?( (-R|--repo)[ =][^ ]+)? [a-z]+ (item-)?list' bin/* lib/*.sh | grep -vE '^[^:]+:[0-9]+: *#|--head ')
[ -z "$raw" ] || fail "a script reads a list without gh_list: $raw"
# A command over several lines is one line here.
raw=$(cd "$PLUGIN" && awk '{ more = sub(/\\$/, ""); l = l $0 }
  !more { if (l ~ /^[^#]*(gh_list|list_) .*--json [A-Za-z,]*comments/) print FILENAME ": " l; l = "" }' bin/* lib/*.sh)
[ -z "$raw" ] || fail "a script reads comments without gh_json_list, so only the first 100: $raw"
for f in "$SKILLS"/*/SKILL.md "$PLUGIN"/briefs/*.md "$PLUGIN"/docs/*.md; do
  # Each command, from the word after `list` to its closing backtick, on one line.
  short=$(tr -s '\n ' '  ' <"$f" | awk -v whole="--limit $GH_LIST_MAX( |$)" '{
    n = split($0, c, /gh (issue|pr|label|project) list/)
    for (i = 2; i <= n; i++) {
      sub(/`.*/, "", c[i])
      if (c[i] ~ /--search "<|--head |--limit 1( |$)/) continue
      if (c[i] !~ whole) print "gh ... list" c[i]
      if (c[i] ~ /--json [A-Za-z,]*comments/) print "gh ... list" c[i] " (only 100 comments of each)"
    }
  }')
  [ -z "$short" ] || fail "${f#"$PLUGIN/"}: a list with no --limit $GH_LIST_MAX, or with comments: $short"
done

# Each helper holds one issue: a queued issue goes to a fresh helper, never to one that has an
# issue already.
for f in "$PLUGIN"/briefs/*.md "$SKILLS/run/SKILL.md" "$ROOT/CONTRACT.md"; do
  second=$(grep -nE 'QUEUE #|GO ON with|Your queue:|working #' "$f" | head -1)
  [ -z "$second" ] || fail "$(basename "$f") tells a helper to take a second issue: $second"
done
queue=$(sed -n '/^\*\*A queue per slot\*\*/,/^\*\*Before each new helper/p' "$SKILLS/run/SKILL.md" | tr -s '\n ' '  ')
[[ $queue == *'always goes to a fresh helper'* ]] || fail "run's \"A queue per slot\" does not give a queued issue to a fresh helper"

# The labels: CONTRACT.md's list (up to "The owner's name") and setup's table.
contract_labels=$(sed -n '/^## The labels/,/^## /p' "$ROOT/CONTRACT.md" | tr '\n' ' ' |
  sed -E "s/The owner's name.*//" | grep -oE '`[^`]+`' | tr -d '`' | grep -v '[*/]' | sort)
setup_labels=$(sed -n '/^## 4. The labels/,/^## /p' "$SKILLS/setup/SKILL.md" |
  grep -E '^\| `' | cut -d'|' -f2 | tr -d '` ' | sort)
[ -n "$contract_labels" ] || fail "CONTRACT.md lists no labels"
[ "$contract_labels" = "$setup_labels" ] ||
  fail "setup's labels table and CONTRACT.md's label list differ: $(diff <(echo "$contract_labels") <(echo "$setup_labels") | grep -E '^[<>]' | tr '\n' ' ')"

# The parts that are off until setup turns them on.
for s in qa:parts.qa phone-check:parts.phone_check bug-reports:parts.bug_reports; do
  f=$SKILLS/${s%%:*}/SKILL.md
  [ -f "$f" ] || { fail "no skill ${s%%:*}"; continue; }
  text=$(tr -s '
 ' '  ' <"$f")
  [[ $text == *"\`${s#*:}\`"* && $text == *"is off in this project"* ]] || fail "${s%%:*} does not say when ${s#*:} is off"
done
run_text=$(tr -s '
 ' '  ' <"$SKILLS/run/SKILL.md")
[[ $run_text == *"QA after a deploy"*"only when at most one helper runs"* ]] || fail "run does not keep the QA sweep to at most one helper"
[[ $run_text == *"skills/bug-reports/SKILL.md"* ]] || fail "run does not do the users' reports"
reports=$(tr -s '
 ' '  ' <"$SKILLS/bug-reports/SKILL.md")
[[ $reports == *"at most 5 at a time"* ]] || fail "bug-reports does not start its judges side by side, at most 5"
grep -q 'subagent_type: ap:reader' "$SKILLS/bug-reports/SKILL.md" || fail "bug-reports does not start the ap:reader agent"
grep -q 'general-purpose' "$SKILLS/bug-reports/SKILL.md" && fail "bug-reports names a general-purpose agent"
[ "$(grep -m1 '^tools:' "$PLUGIN/agents/reader.md")" = "tools: Read, Grep, Glob" ] || fail "the reader agent may do more than read"

[ "$FAILED" = 0 ] && echo "skills: ok"
exit "$FAILED"
