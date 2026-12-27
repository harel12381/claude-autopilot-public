# shellcheck shell=bash
# The claims on issues, shared by every computer that works on the repository. Loaded with
# `source` from inside a git checkout; it only defines functions.
#
# A claim is the ref refs/ap-claims/<issue> on origin. It points to an empty commit whose message
# says who holds the issue:
#
#   ap-claim #47
#
#   user: dana
#   computer: dana-pc
#   since: 2026-12-11T10:00:00Z
#   run: 20261211-1000-ab12        (only when a run took it)
#   queued: 2026-12-11T11:00:00Z   (only while it waits for its turn in that run)
#
# Origin creates, moves and deletes a ref in one step, and a push with --force-with-lease fails
# when the ref is not what the pusher last saw. So two computers that take the same issue at the
# same moment never both win. A claim never runs out: it ends when its holder gives it back, when
# its issue is closed (ap-claim prune), or when someone takes it on purpose (ap-claim take --force).
#
# A queued claim is the one kind that runs out. A run that got issue numbers claims all of them at its
# start (ap-claim queue), long before the last one starts. `queued` is the last time that run was seen:
# `ap-run alive` and `hold` renew it. When no helper has started on the issue and the run was not seen
# for CLAIM_QUEUE_H hours, the run is gone (a crash, a closed computer), and the claim counts no more.
# The helper that starts makes it a real claim (ap-claim take), which never runs out.
#
# The holder is a person on one computer: the GitHub login (gh api user) and the computer's name
# (uname -n). Both are kept in the run folder the first time, and read from there after: a Mac's
# name changes with the network, and a claim must stay its holder's. AP_CLAIM_USER and
# AP_CLAIM_COMPUTER set them instead (the tests do).
#
# The claims are read from a copy under refs/ap-claims/* in the shared .git folder, fetched fresh
# by claims_fetch under ap-git-sync's lock (two fetches at once fail in one .git folder).

# shellcheck source=plugins/ap/lib/dirlock.sh
source "$(dirname "${BASH_SOURCE[0]}")/dirlock.sh"

CLAIMS=refs/ap-claims
CLAIM_QUEUE_H=12 # hours; ap-run counts a run that was not seen for so long as gone too (FRESH_MIN)
CLAIMS_COMMON=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) ||
  { echo "ap-claim: $PWD is not inside a git repository" >&2; exit 2; }

claim_user() { # the GitHub login of this computer's gh; asked once, then kept
  local f=$CLAIMS_COMMON/ap-autopilot/claim-user login
  if [ -n "${AP_CLAIM_USER:-}" ]; then echo "$AP_CLAIM_USER"; return 0; fi
  if [ -s "$f" ]; then cat "$f"; return 0; fi
  login=$(gh api user --jq .login) && [ -n "$login" ] ||
    { echo "ap-claim: could not ask gh who you are (gh api user)" >&2; return 2; }
  mkdir -p "${f%/*}" && echo "$login" >"$f"
  echo "$login"
}

claim_computer() { # this computer's name, as its first claim kept it
  local f=$CLAIMS_COMMON/ap-autopilot/claim-computer
  if [ -n "${AP_CLAIM_COMPUTER:-}" ]; then echo "$AP_CLAIM_COMPUTER"; return 0; fi
  if [ ! -s "$f" ]; then mkdir -p "${f%/*}" && uname -n >"$f" || return 2; fi
  cat "$f"
}

claims_fetch() { # the claims on origin into refs/ap-claims/*, the gone ones removed; 2: it failed
  local lock=$CLAIMS_COMMON/ap-git.lock rc=0
  dirlock_take "$lock" "ap-claim (since $(date +%H:%M:%S))" "${AP_GIT_STUCK_SECONDS:-600}" 0.2 \
    "ap-claim: waiting for the git" >&2 || return 2
  git fetch -q --prune --no-tags origin "+$CLAIMS/*:$CLAIMS/*" || rc=2
  dirlock_free "$lock"
  [ $rc = 0 ] || echo "ap-claim: could not read the claims from origin (git's words are above)" >&2
  return $rc
}

claim_fields() { # sha: "<user>\t<computer>\t<since>\t<run>\t<queued>" from its commit message
  git cat-file commit "$1" | awk -F': ' '
    body && $1 == "user" { u = $2 } body && $1 == "computer" { c = $2 }
    body && $1 == "since" { s = $2 } body && $1 == "run" { r = $2 } body && $1 == "queued" { q = $2 }
    !body && $0 == "" { body = 1 }
    END { printf "%s\t%s\t%s\t%s\t%s\n", u, c, s, r, q }'
}

claims_tsv() { # the fetched claims, one per line: issue, sha, user, computer, since, run, mine (1/0),
  # queued (the last time its run was seen, or empty), and `gone` when it ran out
  local me_user me_computer n sha fields mine queued cutoff
  cutoff=$(TZ=UTC printf '%(%Y-%m-%dT%H:%M:%SZ)T' $((EPOCHSECONDS - CLAIM_QUEUE_H * 3600)))
  me_user=$(claim_user) || return 2
  me_computer=$(claim_computer) || return 2
  git for-each-ref --format='%(refname:lstrip=2) %(objectname)' "$CLAIMS/" |
    while read -r n sha; do
      [[ $n =~ ^[0-9]+$ ]] || continue
      fields=$(claim_fields "$sha") || continue
      queued=${fields##*$'\t'} fields=${fields%$'\t'*}
      [ -z "$queued" ] || [[ $queued > $cutoff ]] || queued+=$'\t'gone
      IFS=$'\t' read -r u c _ <<<"$fields"
      mine=0; [ "$u" = "$me_user" ] && [ "$c" = "$me_computer" ] && mine=1
      printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$sha" "$fields" "$mine" "$queued"
    done | sort -n
}

claim_line() { # issue: its line of claims_tsv, or nothing
  awk -F'\t' -v n="$1" '$1 == n' <<<"$CLAIMS_NOW"
}

claims_held_by_others() { # issues...: "#N: held by ..." for each one someone else holds; 1 when none
  local n line found=1
  for n in "$@"; do
    line=$(claim_line "$n")
    if [ -n "$line" ] && [ "$(cut -f7 <<<"$line")" != 1 ]; then
      echo "#$n: held by $(claim_who "$line")"; found=0
    fi
  done
  return $found
}

claim_who() { # a claims_tsv line: "dana on dana-pc since 2026-12-11 10:00 UTC", and that it is queued
  local s
  s=$(cut -f5 <<<"$1")
  printf '%s on %s since %s%s\n' "$(cut -f3 <<<"$1")" "$(cut -f4 <<<"$1")" "$(sed -E 's/T([0-9]{2}:[0-9]{2}).*/ \1 UTC/' <<<"$s")" \
    "$([ -z "$(cut -f8 <<<"$1")" ] || echo ", waiting in its run")"
}

claims_load() { # fetch, then keep the claims in CLAIMS_NOW for claim_line, and the queued ones that ran
  # out, which count no more, in CLAIMS_GONE
  local all
  claims_fetch || return 2
  all=$(claims_tsv) || return 2
  CLAIMS_NOW=$(awk -F'\t' '$9 != "gone"' <<<"$all")
  # shellcheck disable=SC2034 # ap-claim reads it
  CLAIMS_GONE=$(awk -F'\t' '$9 == "gone"' <<<"$all")
}
