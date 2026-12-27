#!/usr/bin/env bash
# Tests ap-claim, the claims on issues that every computer shares, against a throwaway bare
# repository as origin and a fake `gh` (first on PATH):
#   - take: a free issue becomes yours; an issue you hold already counts; an issue another person
#     or another computer of yours holds stops it, takes nothing, and says who holds it; a group
#     is all or nothing;
#   - many computers take the same issue at the same moment: exactly one wins, the others say who;
#   - take --force: takes the issue from its holder, writes who took it from whom on the issue,
#     and many forces at once still leave one holder;
#   - release: only your own claims, all or nothing; check: exit 0 only when every one is yours;
#   - list (and --tsv); prune: removes the claims of closed issues, and keeps one gh cannot
#     answer for;
#   - ap-git-sync push refuses a branch whose issue someone else holds, and pushes when it is yours
#     or nobody's;
#   - a claim never runs out: a week-old claim still stops take;
#   - queue: claims each free number for a run, says who holds the others (exit 1); take makes such a
#     claim a plain one; release --queued gives back only what never started; one whose run was not
#     seen for 12 hours counts no more, and anyone may take it; renew keeps it; the queue of another
#     run that goes on on this computer is left alone, the one of a run that is over is not;
#   - many computers queue the same numbers at once: each number has one holder;
#   - a push that fails for another reason is exit 2, never "held";
#   - the computer's name is kept the first time, and read from there after.
#
#   bash tests/claim-test.sh
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILED=0
fail() { echo "claim-test: $*" >&2; FAILED=1; }

g init -q --bare -b main "$T/origin.git" || exit 1
clone() { # name: a checkout of origin, as one computer's main checkout
  g clone -q "$T/origin.git" "$T/$1" 2>/dev/null || exit 1
  write_config "$T/$1" '{ "repo": "o/n", "owner": "Dana", "main_branch": "main" }'
  echo ".claude/" >>"$T/$1/.git/info/exclude"
}
clone a
g -C "$T/a" commit -q --allow-empty -m init && g -C "$T/a" push -q origin main || exit 1
clone b
clone c

mkdir "$T/bin"
cat >"$T/bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$T/gh-calls"
case "\$*" in
  "issue comment"*) [ -z "\${FAKE_GH_FAIL:-}" ] || exit 1 ;;
  "issue view"*) set -- \$*; case " \${FAKE_CLOSED:-} " in *" \$3 "*) echo CLOSED ;; *" x\$3 "*) exit 1 ;; *) echo OPEN ;; esac ;;
  "api user"*) echo gh-login ;;
  *) echo "fake gh: no answer for \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH"

as() { # checkout, user, computer, ap-claim args...: ap-claim as that person on that computer
  (cd "$T/$1" && AP_CLAIM_USER=$2 AP_CLAIM_COMPUTER=$3 ap-claim "${@:4}")
}
expect() { # what, wanted exit, the words that must be there (or ""), command...
  local what=$1 want=$2 words=$3 out rc
  shift 3
  out=$("$@" 2>&1); rc=$?
  [ "$rc" = "$want" ] || fail "$what: exit $rc, want $want: $out"
  [ -z "$words" ] || grep -qF -- "$words" <<<"$out" || fail "$what: no '$words' in: $out"
}
on_origin() { g -C "$T/origin.git" for-each-ref --format='%(refname)' refs/ap-claims/ | sort | paste -sd' ' -; }

# take, check, the same person, another computer, another person
expect "take a free issue" 0 "#47: yours (dana on pc)" as a dana pc take 47
expect "take it again" 0 "#47: already yours" as a dana pc take '#47'
expect "check it" 0 "#47: yours" as a dana pc check 47
expect "the same person on another computer" 1 "#47: held by dana on pc since" as b dana laptop take 47
expect "another person" 1 "#47: held by dana on pc since" as b sam pc2 take 47
expect "check by another" 1 "#47: not yours: held by dana" as b sam pc2 check 47
expect "check of no claim" 1 "#9: not yours: no claim" as a dana pc check 9

# a group is all or nothing
expect "a group with a held issue" 1 "#47: held by dana" as b sam pc2 take 48 47 49
[ "$(on_origin)" = "refs/ap-claims/47" ] || fail "a failed group left claims: $(on_origin)"
expect "a free group, run id" 0 "#49: yours" as b sam pc2 take --run r1 48 49
grep -qx "run: r1" <<<"$(g -C "$T/origin.git" cat-file commit refs/ap-claims/48)" || fail "the run id is not in the claim"

# list
expect "list" 0 "#48: sam on pc2 since" as a dana pc list
expect "list marks yours" 0 "#47: dana on pc since" as a dana pc list
grep -q "^#47: .*(yours)$" <<<"$(as a dana pc list)" || fail "list does not mark #47 as yours"
tsv=$(as a dana pc list --tsv | awk -F'\t' '$1 == 47 { print $3, $4, $7 }')
[ "$tsv" = "dana pc 1" ] || fail "list --tsv for #47: '$tsv'"

# release: only yours, all or nothing
expect "release another's" 1 "#47: held by dana on pc" as b sam pc2 release 47 48
[ "$(on_origin)" = "refs/ap-claims/47 refs/ap-claims/48 refs/ap-claims/49" ] || fail "a failed release removed claims: $(on_origin)"
expect "release yours" 0 "#48: released" as b sam pc2 release 48 49
[ "$(on_origin)" = "refs/ap-claims/47" ] || fail "release left: $(on_origin)"
expect "release no claim" 0 "#48: no claim" as b sam pc2 release 48

# a claim never runs out: a claim from long ago still holds
old=$(GIT_AUTHOR_NAME=x GIT_AUTHOR_EMAIL=x GIT_COMMITTER_NAME=x GIT_COMMITTER_EMAIL=x \
  g -C "$T/c" commit-tree "$(g -C "$T/c" mktree </dev/null)" -m "ap-claim #50" \
  -m $'user: lee\ncomputer: old\nsince: 2020-01-01T00:00:00Z')
g -C "$T/c" push -q origin "$old:refs/ap-claims/50" || fail "could not push an old claim"
expect "an old claim holds" 1 "#50: held by lee on old since 2020-01-01 00:00 UTC" as a dana pc take 50

# take --force: from its holder, with a comment on the issue
rm -f "$T/gh-calls"
expect "take --force" 0 "#50: yours (dana on pc)" as a dana pc take --force 50
grep -q "issue comment 50 --repo o/n --body \*\*Taken over.\*\* dana on pc took this issue on purpose from lee on old since 2020-01-01" "$T/gh-calls" ||
  fail "take --force wrote no comment: $(cat "$T/gh-calls" 2>/dev/null)"
expect "the old holder" 1 "#50: not yours: held by dana on pc" as c lee old check 50
FAKE_GH_FAIL=1 expect "take --force, comment fails" 3 "could not be written" as c lee old take --force 50
expect "taken back all the same" 0 "#50: yours" as c lee old check 50

# many computers, the same issue, the same moment: exactly one wins
race() { # issue, extra take args...: starts 6 takes at once, prints how many won
  local i
  for i in 1 2 3 4 5 6; do
    [ -d "$T/r$i" ] || clone "r$i"
    (cd "$T/r$i" && AP_CLAIM_USER="u$i" AP_CLAIM_COMPUTER="m$i" ap-claim take "${@:2}" "$1" >"$T/race-$i" 2>&1; echo $? >"$T/race-$i.rc") &
  done
  wait
  cat "$T"/race-*.rc | grep -cx 0
}
won=$(race 60)
[ "$won" = 1 ] || fail "6 takes at once: $won won ($(cat "$T"/race-*))"
holder=$(g -C "$T/origin.git" cat-file commit refs/ap-claims/60 | sed -n 's/^user: //p')
grep -qx 0 "$T/race-${holder#u}.rc" || fail "the winner ($holder) is not the one that holds #60"
grep -hq "held by $holder on" "$T"/race-*[!c] || fail "the losers do not say who holds #60: $(cat "$T"/race-*[!c])"
won=$(race 60 --force)
[ "$won" -ge 1 ] || fail "6 forces at once: none won"
expect "one holder after the forces" 0 "#60:" as a dana pc list

# prune: the claims of closed issues; one gh cannot answer for stays, and prune says so
expect "prune" 2 "#47: closed, claim removed (dana on pc" env FAKE_CLOSED="47 x50" bash -c "cd '$T/a' && AP_CLAIM_USER=dana AP_CLAIM_COMPUTER=pc ap-claim prune"
[ "$(on_origin)" = "refs/ap-claims/50 refs/ap-claims/60" ] || fail "prune left: $(on_origin)"

# ap-git-sync push: not a branch of an issue someone else holds
(cd "$T/a" && g switch -q -c fix/50-thing && g commit -q --allow-empty -m w) || fail "no branch"
expect "push, issue held by another" 1 "#50 is held by lee on old" env AP_CLAIM_USER=dana AP_CLAIM_COMPUTER=pc ap-git-sync -C "$T/a" push
expect "push, issue yours" 0 "origin/fix/50-thing is HEAD" env AP_CLAIM_USER=lee AP_CLAIM_COMPUTER=old ap-git-sync -C "$T/a" push
(cd "$T/a" && g switch -q -c fix/77-free && g commit -q --allow-empty -m w) || fail "no branch"
expect "push, no claim" 0 "origin/fix/77-free is HEAD" env AP_CLAIM_USER=dana AP_CLAIM_COMPUTER=pc ap-git-sync -C "$T/a" push

# a push that fails for another reason than a claim (no origin there): exit 2, not "held"
(cd "$T/c" && g remote set-url --push origin "$T/nowhere.git") || fail "no push url"
expect "take, push fails" 2 "git could not push the claims" as c lee old take 70
expect "release, push fails" 2 "git could not push" as c lee old release 50
(cd "$T/c" && g remote set-url --push origin "$T/origin.git") || fail "no push url"

# the computer's name is kept the first time: a new name later still holds the old claims
(cd "$T/c" && env -u AP_CLAIM_COMPUTER AP_CLAIM_USER=lee ap-claim take 71 >/dev/null) || fail "no claim on #71"
first=$(cat "$T/c/.git/ap-autopilot/claim-computer")
[ "$first" = "$(uname -n)" ] || fail "the computer's name kept: '$first'"
echo renamed-pc >"$T/c/.git/ap-autopilot/claim-computer"
expect "a renamed computer is another" 1 "held by lee on $first" env -u AP_CLAIM_COMPUTER AP_CLAIM_USER=lee bash -c "cd '$T/c' && ap-claim check 71"
echo "$first" >"$T/c/.git/ap-autopilot/claim-computer"
expect "the kept name holds it" 0 "#71: yours" env -u AP_CLAIM_COMPUTER AP_CLAIM_USER=lee bash -c "cd '$T/c' && ap-claim check 71"

# queue: the numbers of a run, claimed at its start
state="$T/a/.git/ap-autopilot"
queued() { g -C "$T/origin.git" cat-file commit "refs/ap-claims/$1" 2>/dev/null | sed -n 's/^queued: //p'; }
age() { # issue, hours: sets its queued claim's sign of life that many hours back, on origin
  local body sha
  body=$(g -C "$T/origin.git" cat-file commit "refs/ap-claims/$1" | sed '1,/^$/d; /^queued: /d')
  sha=$(g -C "$T/origin.git" commit-tree "$(g -C "$T/origin.git" mktree </dev/null)" \
    -m "$body"$'\n'"queued: $(TZ=UTC printf '%(%Y-%m-%dT%H:%M:%SZ)T' $((EPOCHSECONDS - $2 * 3600)))")
  g -C "$T/origin.git" update-ref "refs/ap-claims/$1" "$sha"
}
as b sam pc2 take 82 >/dev/null || fail "no claim on #82"
expect "queue, one is held" 1 "#82: held by sam on pc2" as a dana pc queue --run q1 81 82 83 84
[ -n "$(queued 81)" ] && [ -n "$(queued 83)" ] && [ -z "$(queued 82)" ] || fail "queue did not take each free one: $(on_origin)"
[ -f "$state/queued-q1" ] || fail "queue leaves no mark for ap-run"
expect "a queued issue is held" 1 "#83: held by dana on pc since" as b sam pc2 take 83
expect "and says that it waits" 0 "waiting in its run" as b sam pc2 list
expect "a push to a queued issue" 1 "#83 is held by dana" env AP_CLAIM_USER=sam AP_CLAIM_COMPUTER=pc2 bash -c "cd '$T/b' && git switch -q -c fix/83-x && ap-git-sync push"
expect "take, by the helper" 0 "#81: yours" as a dana pc take --run q1 81
[ -z "$(queued 81)" ] || fail "take left #81 queued"
expect "queue again" 0 "#83: already yours" as a dana pc queue --run q1 81 83
[ -z "$(queued 81)" ] || fail "queue made a claim of a helper a queued one"
# Another run on the same computer: held while the first goes on, free for it once that is over.
mkdir -p "$state" && : >"$state/run-q1"
expect "another run here" 1 "#83: held by dana on pc" as a dana pc queue --run q2 83
expect "another run here, take" 1 "#83: held by dana on pc" as a dana pc take --run q2 83
rm "$state/run-q1"
expect "the run is over" 0 "#83: yours (dana on pc), waiting in the run q2" as a dana pc queue --run q2 83
# release --queued: only that run's, and only what never started
expect "release --queued" 0 "#84: released" as a dana pc release --queued --run q1
[[ "$(on_origin)" == *"/81 "*"/82 "*"/83"* && "$(on_origin)" != *"/84"* ]] || fail "release --queued left: $(on_origin)"
expect "release --queued, nothing left" 0 "" as a dana pc release --queued --run q1
# A run that died: 11 hours are not enough, 13 are; renew keeps it as long as nobody took it.
age 83 11
expect "a run not seen for 11 hours" 1 "#83: held by dana" as b sam pc2 take 83
age 83 13
expect "a run not seen for 13 hours, back in time" 0 "" as a dana pc renew --run q2
expect "renewed" 1 "#83: held by dana" as b sam pc2 take 83
since=$(as a dana pc list --tsv | awk -F'\t' '$1 == 83 { print $5, $8 }')
age 83 13
grep -q '#83:' <<<"$(as b sam pc2 list)" && fail "a queued claim that ran out is listed"
expect "it ran out: free for others" 0 "#83: yours (sam on pc2)" as b sam pc2 take 83
expect "renew takes nothing back" 0 "" as a dana pc renew --run q2
expect "it stays the other's" 0 "#83: yours" as b sam pc2 check 83
[ -n "$since" ] || fail "no queued claim in --tsv"
as a dana pc queue --run q3 85 >/dev/null || fail "no queued claim on #85"
age 85 13
expect "prune says so" 0 "#85: its run was not seen since" env AP_CLAIM_USER=sam AP_CLAIM_COMPUTER=pc2 bash -c "cd '$T/b' && ap-claim prune"
[[ "$(on_origin)" != *"/85"* ]] || fail "prune left #85"
expect "queue --force" 0 "#82: yours (dana on pc), waiting" as a dana pc queue --force --run q3 82
grep -q "issue comment 82 .*from sam on pc2" "$T/gh-calls" || fail "queue --force wrote no comment"
# Six computers queue the same numbers at once: each number has exactly one holder.
for i in 1 2 3 4 5 6; do
  (cd "$T/r$i" && AP_CLAIM_USER="u$i" AP_CLAIM_COMPUTER="m$i" ap-claim queue --run "r$i" 91 92 93 >"$T/queue-$i" 2>&1) &
done
wait
for n in 91 92 93; do
  [ "$(grep -l "^#$n: yours" "$T"/queue-* | wc -l | tr -d ' ')" = 1 ] || fail "#$n: not one holder: $(cat "$T"/queue-*)"
done
expect "queue with no run" 2 "usage" as a dana pc queue 95
expect "release --queued with no run" 2 "usage" as a dana pc release --queued

# usage
expect "no numbers" 2 "usage" as a dana pc take
expect "not a number" 2 "usage" as a dana pc take x1

[ $FAILED = 0 ] && echo "claim-test: passed"
exit $FAILED
