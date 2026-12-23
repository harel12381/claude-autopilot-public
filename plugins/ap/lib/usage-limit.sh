# shellcheck shell=bash
# When a usage limit of Claude ends, read from its message. Loaded with `source` by ap-limit-hook;
# it only defines a function.
#
# The messages (the time is this computer's own):
#   You've hit your session limit · resets 3:45pm           a clock time: less than a day away
#   You've hit your weekly limit · resets Dec 13 at 7pm     a day too: more than a day away
#   Server is temporarily limiting requests (not your usage limit)    over in a moment

LIMIT_LONGEST=$((5 * 3600)) # the session limit's window: no wait for it is longer

limit_left() { # message, seconds since midnight now: the seconds until the limit ends. Exit 1: it
  # ends more than a day from now.
  local h m half left
  local clock='resets (at )?([0-9]{1,2})(:([0-9]{2}))? ?([aApP][mM])?([^0-9a-zA-Z:]|$)'
  if [[ $1 =~ $clock ]]; then
    h=$((10#${BASH_REMATCH[2]})) m=$((10#${BASH_REMATCH[4]:-0})) half=${BASH_REMATCH[5],,}
    case $half in am | pm) h=$((h % 12)) ;; esac
    [ "$half" != pm ] || h=$((h + 12))
    left=$((h * 3600 + m * 60 - $2))
    # A time that passed is tomorrow's, but not one of the last hour: the message can be older
    # than the limit's end.
    if [ $left -le -3600 ]; then left=$((left + 86400))
    elif [ $left -gt $((86400 - 3600)) ]; then left=0 # the last hour of yesterday
    fi
    echo $((left > 0 ? left : 0))
  elif [[ $1 == *"resets "* ]]; then return 1
  elif [[ $1 == *"not your usage limit"* ]]; then echo 0
  else echo $LIMIT_LONGEST # no time in it: the longest it can last
  fi
}
