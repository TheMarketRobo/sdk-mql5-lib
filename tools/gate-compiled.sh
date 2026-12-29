#!/usr/bin/env bash
# tools/gate-compiled.sh — MetaEditor has compiled these headers (#36).
#
# MetaEditor is the only MQL compiler. It runs on a machine of ours, and this repository is public, so no job
# here may hold the key to that machine. The headers are compiled in a private repository of ours instead, whose
# compile check runs on its own pull requests, and the verdict comes here as a commit status with the name
# `MetaEditor compile`. Only somebody who may write to this repository can set one. This gate reads it:
#
#   - The headers are those of `main`: there is nothing to compile. Passes.
#   - A commit of this change has the headers of HEAD, and its newest verdict is a success. Passes. So a later
#     commit that touches no header needs no new compile, and one that does needs one.
#   - On `main` itself, the change is the pull request that landed as HEAD.
#   - A refused compile, no verdict, or no answer from GitHub fails.
#
# How a verdict gets here: CLAUDE.md, "The compile check".
#
# Needs git, gh, and a checkout that has origin/main.
# Exit 0 = compiled, or nothing to compile; 1 = anything else. With --local, 3 = no verdict yet, which
# tools/verify-local.sh shows as a NOTE.

set -u
REPO=TheMarketRobo/sdk-mql5-lib
NAME="MetaEditor compile"
no_verdict=1
[ "${1:-}" != --local ] || no_verdict=3

cd "$(dirname "$0")/.." || exit 1
fail() { echo "gate-compiled: $*" >&2; exit 1; }

same_headers() { # <commit> — as HEAD's
  git diff --quiet "$1" HEAD -- '*.mqh'
  case $? in 0) return 0 ;; 1) return 1 ;; *) fail "git cannot compare $1 with HEAD" ;; esac
}

git rev-parse -q --verify 'origin/main^{commit}' >/dev/null || fail "this checkout has no origin/main to compare with"
head="$(git rev-parse HEAD)"
base="$(git merge-base HEAD origin/main)" || fail "HEAD and origin/main share no commit"
commits="$(git rev-list "$base..HEAD")"
landed=no
if [ "$base" = "$head" ]; then
  landed=yes commits="$head"
  base="$(git rev-parse -q --verify 'HEAD^1')" || fail "HEAD has no parent to compare with"
fi

if [ "$no_verdict" -eq 3 ] && ! git diff --quiet HEAD -- '*.mqh'; then
  echo "gate-compiled: a header has a change that is not committed, and a verdict is about a commit."
  exit 3
fi
if same_headers "$base"; then
  echo "gate-compiled: no header differs from main's: there is nothing to compile."
  exit 0
fi

if [ "$landed" = yes ]; then
  numbers="$(gh api "repos/$REPO/commits/$head/pulls" --jq '.[].number')" || fail "GitHub did not say which pull request landed as $head"
  for number in $numbers; do
    git fetch -q origin "refs/pull/$number/head" || fail "GitHub did not give the commits of pull request $number"
    commits="$commits $(git rev-list FETCH_HEAD "^$base")"
  done
fi

for commit in $commits; do
  same_headers "$commit" || continue
  state="$(gh api "repos/$REPO/commits/$commit/statuses?per_page=100" --jq "[.[] | select(.context == \"$NAME\")][0].state // \"\"")" ||
    fail "GitHub did not give the verdicts on $commit"
  case "$state" in
    success)
      echo "gate-compiled: MetaEditor compiled these headers, at $commit."
      exit 0
      ;;
    failure | error) fail "these headers did not compile in MetaEditor, at $commit." ;;
  esac
done

echo "gate-compiled: no verdict of MetaEditor on these headers yet. How to get one: CLAUDE.md, \"The compile check\"." >&2
exit "$no_verdict"
