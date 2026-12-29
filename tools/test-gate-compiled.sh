#!/usr/bin/env bash
# tools/test-gate-compiled.sh — tools/gate-compiled.sh, run on small repositories with a stand-in for `gh`.
#
# Each case is a change to a header or to a document, on a branch, as the merge commit that CI checks out,
# or landed on `main`, with or without a verdict of MetaEditor's on one of its commits.
#
# Local-only: tools/verify-local.sh runs it. Needs jq. Exit 0 = pass, 1 = fail, 2 = it could not run.

set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

SDK="$(cd "$(dirname "$0")/.." && pwd)" || exit 2
command -v jq >/dev/null 2>&1 || { echo "test-gate-compiled: jq is required (brew install jq)." >&2; exit 2; }
WORK="$(mktemp -d)" || exit 2
trap 'rm -rf "${WORK:?}"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# `gh api <path> --jq <filter>`: the answer is a file named after the path; no file is an empty list, and
# GH_DOWN is a GitHub that does not answer.
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$2" >> "$ANSWERS/asked"
[ -z "${GH_DOWN:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
answer="$ANSWERS/$(printf '%s' "${2%%\?*}" | tr / _)"
if [ -f "$answer" ]; then jq -r "$4" "$answer"; else echo '[]' | jq -r "$4"; fi
GH
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

FAILS=0
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; git add "$1"; }
save() { git commit -qm "$1" && git rev-parse HEAD; }
api() { printf '%s/repos_TheMarketRobo_sdk-mql5-lib_commits_%s_%s' "$ANSWERS" "$1" "$2"; }
verdicts() { # <commit> <state> ... — the newest first, as GitHub lists them
  local commit="$1" list="" state
  shift
  for state in "$@"; do list="$list${list:+,}{\"context\":\"MetaEditor compile\",\"state\":\"$state\"}"; done
  printf '[{"context":"another check","state":"success"},%s]\n' "$list" > "$(api "$commit" statuses)"
}

# A repository with a header and a document on main, and a clone of it on the branch `change`.
case_() { # <name>
  NAME="$1"
  export ANSWERS="$WORK/$NAME/answers"
  mkdir -p "$ANSWERS" && : > "$ANSWERS/asked"
  git init -q --bare -b main "$WORK/$NAME/origin.git"
  git clone -q "$WORK/$NAME/origin.git" "$WORK/$NAME/clone" 2>/dev/null
  cd "$WORK/$NAME/clone" || exit 2
  git checkout -q -b main 2>/dev/null
  put tools/gate-compiled.sh "$(cat "$SDK/tools/gate-compiled.sh")"
  put Core/A.mqh "int a = 1;"
  put README.md "one"
  save start >/dev/null && git push -q origin main 2>/dev/null
  git checkout -q -b change
}
wants() { # <exit code> <words, or -> [argument]
  local code
  bash tools/gate-compiled.sh ${3:+"$3"} > "$WORK/out" 2>&1; code=$?
  if [ "$code" -eq "$1" ] && { [ "$2" = - ] || grep -qF -- "$2" "$WORK/out"; }; then echo "  ok   $NAME"
  else
    echo "  FAIL $NAME: exit $code, wanted $1 and \"$2\""
    sed 's/^/         /' "$WORK/out"
    FAILS=$((FAILS + 1))
  fi
}
# The change as CI checks it out for a pull request: merged with main, on no branch.
as_a_pull_request() { git fetch -q origin && git checkout -q --detach origin/main && git merge -q --no-ff -m merge change; }
# The change landed on main as one commit, of pull request 7; its branch is gone.
landed() {
  git push -q origin change:refs/pull/7/head
  git checkout -q main && git merge -q --squash change >/dev/null && git commit -qm "squash (#7)" && git push -q origin main 2>/dev/null
  git branch -qD change
  printf '[{"number":7}]\n' > "$(api "$(git rev-parse HEAD)" pulls)"
}

case_ a_document_needs_no_compile
put README.md two; save doc >/dev/null
wants 0 "no header differs"
[ ! -s "$ANSWERS/asked" ] || { echo "  FAIL $NAME: GitHub was asked"; FAILS=$((FAILS + 1)); }

case_ a_header_without_a_verdict_is_red
put Core/A.mqh "int a = 2;"; save header >/dev/null
wants 1 "no verdict"

case_ a_compiled_header_is_green
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
wants 0 "compiled"

case_ a_refused_header_is_red
put Core/A.mqh "int a = ;"; verdicts "$(save header)" failure
wants 1 "did not compile"

case_ the_newest_verdict_counts
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" failure success
wants 1 "did not compile"

case_ an_unfinished_compile_is_no_verdict
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" pending success
wants 1 "no verdict"

case_ a_document_after_the_compile_needs_no_second_one
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
put README.md two; save doc >/dev/null
wants 0 "compiled"

case_ a_header_after_the_compile_needs_a_second_one
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
put Core/B.mqh "int b = 1;"; save another >/dev/null
wants 1 "no verdict"

case_ a_deleted_header_needs_a_compile
git rm -q Core/A.mqh; save gone >/dev/null
wants 1 "no verdict"

case_ a_pull_request_has_the_verdict_of_its_head
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
as_a_pull_request
wants 0 "compiled"

case_ a_header_that_changed_on_main_meanwhile_needs_a_compile
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
git checkout -q main; put Core/B.mqh "int b = 1;"; save other >/dev/null; git push -q origin main 2>/dev/null
as_a_pull_request
wants 1 "no verdict"

case_ a_landed_change_has_the_verdict_of_its_pull_request
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
landed
wants 0 "compiled"

case_ a_landed_change_without_a_verdict_is_red
put Core/A.mqh "int a = 2;"; save header >/dev/null
landed
wants 1 "no verdict"

case_ a_landed_document_needs_no_compile
put README.md two; save doc >/dev/null
landed
wants 0 "no header differs"

case_ no_answer_is_not_a_verdict
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
export GH_DOWN=1
wants 1 "GitHub did not"
landed
wants 1 "GitHub did not"
unset GH_DOWN

case_ without_main_it_is_red
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
git update-ref -d refs/remotes/origin/main
wants 1 "origin/main"

case_ at_home_a_missing_verdict_is_a_note
put Core/A.mqh "int a = 2;"; commit="$(save header)"
wants 3 "no verdict" --local
verdicts "$commit" failure
wants 1 "did not compile" --local

case_ at_home_a_header_that_is_not_committed_is_a_note
put Core/A.mqh "int a = 2;"; verdicts "$(save header)" success
echo "int a = 3;" > Core/A.mqh
wants 3 "not committed" --local

if [ "$FAILS" -ne 0 ]; then echo "test-gate-compiled: $FAILS FAILED"; exit 1; fi
echo "test-gate-compiled: all passed"
