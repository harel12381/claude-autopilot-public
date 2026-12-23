# shellcheck shell=bash
# When a usage limit of Claude ends, read from its message. Loaded with `source` by ap-limit-hook;
# it only defines a function.
#
# The messages (a time is this computer's own):
#   You've hit your session limit · resets 3:45pm           a clock time: in the next 24 hours
#   You've hit your weekly limit · resets Dec 13 at 7pm     a day too: later than that
#   API Error: Server is temporarily limiting requests ...  not a usage limit: over in a moment

limit_left() { # message, seconds since midnight now: the seconds until the limit ends. Exit 1:
  # more than 24 hours, when the message names a day.
  local h m left window=$((5 * 3600)) # of the session limit
  local clock='resets (at )?([0-9]{1,2})(:([0-9]{2}))? ?([aApP][mM])?([^0-9a-zA-Z:]|$)'
  if [[ $1 =~ $clock ]]; then
    h=$((10#${BASH_REMATCH[2]})) m=$((10#${BASH_REMATCH[4]:-0}))
    case ${BASH_REMATCH[5],,} in am) h=$((h % 12)) ;; pm) h=$((h % 12 + 12)) ;; esac
    left=$(((h * 3600 + m * 60 - $2 + 86400) % 86400))
    # Further away than its window (and an hour, for a night the clocks change): it just passed.
    if [ $left -gt $((window + 3600)) ] && [[ $1 =~ (session|5-hour)\ limit ]]; then left=0; fi
    echo $left
  elif [[ $1 == *"resets "* ]]; then return 1
  elif [[ $1 == "API Error:"* ]]; then echo 0
  else echo $window # no time in it: the longest a session limit lasts
  fi
}
