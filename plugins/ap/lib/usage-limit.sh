# shellcheck shell=bash
# When a usage limit of Claude ends, read from its message. Loaded with `source` by ap-limit-hook;
# it only defines a function.
#
# The messages (a time is this computer's own):
#   You've hit your session limit · resets 3:45pm           a clock time: in the next 24 hours
#   You've hit your weekly limit · resets Dec 13 at 7pm     a day too: later than that
#   API Error: Server is temporarily limiting requests ...  not a usage limit: over in a moment

LIMIT_LONGEST=$((5 * 3600)) # the window of the session limit

limit_left() { # message, seconds since midnight now: the seconds until the limit ends. Exit 1: it
  # ends on another day.
  local h m half left
  local clock='resets (at )?([0-9]{1,2})(:([0-9]{2}))? ?([aApP][mM])?([^0-9a-zA-Z:]|$)'
  if [[ $1 =~ $clock ]]; then
    h=$((10#${BASH_REMATCH[2]})) m=$((10#${BASH_REMATCH[4]:-0})) half=${BASH_REMATCH[5],,}
    case $half in am | pm) h=$((h % 12)) ;; esac
    [ "$half" != pm ] || h=$((h + 12))
    left=$((h * 3600 + m * 60 - $2))
    [ $left -ge 0 ] || left=$((left + 86400))
    # Further away than its window (and an hour, for a night the clocks change): it just passed.
    if [ $left -gt $((LIMIT_LONGEST + 3600)) ] && [[ $1 =~ (session|5-hour)\ limit ]]; then left=0; fi
    echo $left
  elif [[ $1 == *"resets "* ]]; then return 1
  elif [[ $1 == "API Error:"* ]]; then echo 0
  else echo $LIMIT_LONGEST # no time in it: the longest a session limit lasts
  fi
}
