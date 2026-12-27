# shellcheck shell=bash
# Which kind of computer this is, for the setting `computers` of .claude/ap.json (work that only one
# kind can do). Loaded with `source`; it only defines functions. AP_SYSTEM sets it by hand (tests).

computer_system() { # prints mac, linux or windows (WSL is linux); another system: its own name
  local name=${AP_SYSTEM:-}
  [ -n "$name" ] || name=$(uname -s)
  case ${name,,} in
    darwin* | mac) echo mac ;;
    linux*) echo linux ;;
    mingw* | msys* | cygwin* | windows*) echo windows ;;
    *) echo "${name,,}" ;;
  esac
}

computer_facts() { # the parts "computer" and "computers" of the facts (lib/facts.sh, lib/issues.py);
  # it needs config.sh and facts.sh. Exit 2: .claude/ap.json cannot be read.
  local setting rc=0
  setting=$(ap_config computers) || rc=$?
  [ $rc != 2 ] || return 2
  part computer; computer_system
  part computers; [ -z "$setting" ] || echo "$setting"
}
