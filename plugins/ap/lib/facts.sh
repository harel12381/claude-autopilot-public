# shellcheck shell=bash
# The facts of ap-list and ap-status, which lib/issues.py reads: parts that each start with a line
# "@@ <name>". Loaded with `source`; it only defines functions. They need $FACTS, a temporary file:
# the lists wait in files next to it ("$FACTS".*), which the script removes at its end.
# shellcheck source=plugins/ap/lib/gh-comments.sh
source "$(dirname "${BASH_SOURCE[0]}")/gh-comments.sh" # gh_json_list, GH_LIST_CUT

part() { printf '@@ %s\n' "$1"; } # name: the start of one part
GH=() # the parts gh_part started, in their order
gh_part() { # name, gh args...: starts one gh list in the background, as a part of the facts
  # (gh_parts prints them), its issues with all their comments, and with a "cut" part when it may not
  # be all of it; when gh fails, an "error" part instead. Each gh call takes a second or more, so they
  # all run at once.
  GH+=("$1")
  { if { part "$1"; gh_json_list "$1" "${@:2}"; } >"$FACTS.$1" 2>"$FACTS.$1.err"; then
      [ -z "$GH_LIST_CUT" ] || { part cut; printf '%s\t%s\n' "$1" "$GH_LIST_CUT"; } >>"$FACTS.$1"
    else
      { part error; echo "$1: $(head -1 "$FACTS.$1.err")"; } >"$FACTS.$1"
    fi
    rm -f "$FACTS.$1.err"; } &
}
gh_parts() { # waits for the parts gh_part started and prints them, in their order
  local n
  wait
  for n in "${GH[@]}"; do cat "$FACTS.$n"; rm -f "$FACTS.$n"; done
}
