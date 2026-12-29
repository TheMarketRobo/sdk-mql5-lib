#!/usr/bin/env bash
# tools/test-ci-hygiene.sh — this repository's CI hygiene, held as tests (#51): each check is
# something a later edit could quietly undo. The wrapper repository has a file like it, with one check
# more, for the tags of this one that its CI fetches, and without the seventh.
#
#   1. every Dependabot entry waits a week and writes a conventional title;
#   2. the commitlint job runs hub's script with the pull request title, on a checkout of one commit;
#   3. no workflow step lints a commit range;
#   4. no checkout leaves a credential behind, and every job has a time limit;
#   5. there is one commitlint config, and the commit-msg hook takes its types from it;
#   6. the pull request template is there;
#   7. every test of the SDK is a step of a job that `required-checks` needs (#36), and every test
#      in tools/ is a gate of tools/verify-local.sh.
#
# That the job's script and the template are byte-identical to hub's masters is gate0's question
# in tools/verify-local.sh, which runs this file as its `ci-hygiene` gate. Local-only.
# Needs yq. Exit 0 = pass, 1 = a check failed, 2 = it could not run.

set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2
command -v yq >/dev/null 2>&1 || { echo "test-ci-hygiene: yq is required (brew install yq)." >&2; exit 2; }

WORK="$(mktemp -d)" || exit 2
trap 'rm -rf "${WORK:?}"' EXIT

FAILS=0
check() { # <what> <what is wrong, empty when nothing is>
  if [ -z "$2" ]; then echo "  ok   $1"
  else
    echo "  FAIL $1"
    printf '%s\n' "$2" | sed 's/^/         /'
    FAILS=$((FAILS + 1))
  fi
}

CI=.github/workflows/ci.yml
WORKFLOWS=()
for f in .github/workflows/*.yml .github/workflows/*.yaml; do [ -f "$f" ] && WORKFLOWS+=("$f"); done
[ "${#WORKFLOWS[@]}" -gt 0 ] || { echo "test-ci-hygiene: no workflow found." >&2; exit 2; }

# 1 ─ Dependabot
entries="$(yq -r '.updates[] | [.["package-ecosystem"], .cooldown["default-days"] // "none",
  .["commit-message"].prefix // "none"] | @tsv' .github/dependabot.yml)"
wrong="$(awk -F'\t' '$2 != "7" { print $1 ": cooldown default-days is " $2 ", not 7" }
  $3 != "chore" { print $1 ": prefix is " $3 ", not chore" }' <<<"$entries")"
[ -n "$entries" ] || wrong=".github/dependabot.yml has no update entry"
check "every Dependabot entry waits a week and writes a conventional title" "$wrong"

# 2 ─ the commitlint job
wrong=""
checkout="$(yq -r '.jobs.commitlint.steps[] | select((.uses // "") | test("^actions/checkout@")) |
  [.with["fetch-depth"] // "1", .with["persist-credentials"] == false] | @tsv' "$CI")"
[ "$checkout" = "$(printf '1\ttrue')" ] ||
  wrong="its checkout is not one commit without a credential (fetch-depth, no credential): $checkout"
title="$(yq -r '.jobs.commitlint.steps[] | select(.run == "bash tools/commitlint-job.sh") | .env.PR_TITLE' "$CI")"
[ "$title" = '${{ github.event.pull_request.title }}' ] ||
  wrong="${wrong:+$wrong
}no step runs \`bash tools/commitlint-job.sh\` with PR_TITLE from the pull request (got: ${title:-nothing})"
check "the commitlint job runs hub's script with the pull request title, on one commit" "$wrong"

# 3 ─ no range lint anywhere
wrong="$(for f in "${WORKFLOWS[@]}"; do
  yq -r '.jobs[].steps[]? | .run // ""' "$f" |
    grep -E -- '(^|[[:space:]])--(from|to|last)([[:space:]=]|$)' | sed "s|^|$f: |"
done)"
check "no workflow step lints a commit range" "$wrong"

# 4 ─ credentials and time limits
wrong="" checkouts=0
for f in "${WORKFLOWS[@]}"; do
  # One job at a time: yq's `.list[] as $n | select(...) | $n` does not filter.
  for job in $(yq -r '.jobs | keys | .[]' "$f"); do
    # One line per checkout: true when it leaves no credential behind.
    drops="$(yq -r ".jobs.\"$job\".steps[]? | select((.uses // \"\") | test(\"^actions/checkout@\")) |
      .with[\"persist-credentials\"] == false" "$f")"
    checkouts=$((checkouts + $(grep -c . <<<"$drops")))
    ! grep -qx false <<<"$drops" || wrong="$wrong$f: keeps a credential after checkout: $job
"
  done
  timeless="$(yq -r '.jobs | to_entries[] | select(.value.uses == null) |
    select(.value["timeout-minutes"] == null) | .key' "$f")"
  [ -z "$timeless" ] || wrong="$wrong$(sed "s|^|$f: has no timeout-minutes: |" <<<"$timeless")
"
done
[ "$checkouts" -gt 0 ] || wrong="no checkout step found: this check looked at nothing"
check "no checkout leaves a credential behind, and every job has a time limit" "${wrong%$'\n'}"

# 5 ─ one commitlint config, and the hook reads it
configs=()
for f in commitlint.config.* .commitlintrc* scripts/commitlint.config.* tools/commitlint.config.*; do
  [ -f "$f" ] && configs+=("$f")
done
wrong=""
[ "${configs[*]-}" = tools/commitlint.config.cjs ] || wrong="expected tools/commitlint.config.cjs alone, got: ${configs[*]-none}"
# In a scratch repository, swap the config's `docs` for `zzz`: a hook that reads it follows.
repo="$WORK/repo"
mkdir -p "$repo/tools" "$repo/.githooks"
cp tools/commit-msg.sh tools/commitlint.config.cjs "$repo/tools/"
cp .githooks/commit-msg "$repo/.githooks/"
git -C "$repo" init -q
hook() { printf '%s\n' "$1" >"$WORK/msg"; (cd "$repo" && bash .githooks/commit-msg "$WORK/msg") >/dev/null 2>&1; }
hook 'docs: a thing' || wrong="${wrong:+$wrong
}the hook refuses \`docs:\` with the config as it is"
sed "s/'docs'/'zzz'/" tools/commitlint.config.cjs >"$repo/tools/commitlint.config.cjs"
hook 'zzz: a thing' || wrong="${wrong:+$wrong
}a type added to the config is refused by the hook: its list is not read from the config"
! hook 'docs: a thing' || wrong="${wrong:+$wrong
}a type removed from the config is still accepted by the hook: its list is not read from the config"
check "one commitlint config, and the commit-msg hook takes its types from it" "$wrong"

# 6 ─ the pull request template
wrong=""
[ -s .github/pull_request_template.md ] || wrong=".github/pull_request_template.md is missing or empty"
check "the pull request template is there" "$wrong"

# 7 ─ every test of the SDK runs before a merge
wrong="" tests=0
steps="$(for job in $(yq -r '.jobs["required-checks"].needs[]' "$CI"); do
  yq -r ".jobs.\"$job\".steps[]? | .run // \"\"" "$CI"
done)"
for t in tools/test-*.sh; do
  grep -qF "bash \"\$ROOT/$t\"" tools/verify-local.sh || wrong="$wrong$t: tools/verify-local.sh does not run it
"
  # These test the repository's own tools, not the SDK.
  case "$t" in tools/test-ci-hygiene.sh | tools/test-gate-*.sh) continue ;; esac
  tests=$((tests + 1))
  grep -qxF "bash $t" <<<"$steps" || wrong="$wrong$t: no job that required-checks needs has the step \`bash $t\`
"
done
[ "$tests" -gt 0 ] || wrong="no test of the SDK found: this check looked at nothing"
check "every test of the SDK runs before a merge, and in the local mirror" "${wrong%$'\n'}"

if [ "$FAILS" -ne 0 ]; then echo "test-ci-hygiene: $FAILS check(s) FAILED"; exit 1; fi
echo "test-ci-hygiene: all checks passed"
