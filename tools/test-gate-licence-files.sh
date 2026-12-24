#!/usr/bin/env bash
# tools/test-gate-licence-files.sh — RED-PROVES tools/gate-licence-files.sh.
# (gap 17 B2, plan gap-closure-7-ownership-and-developers, phase 6.)
#
# A gate that has only ever been seen green is a gate nobody knows can fail
# (delivery-overhaul P1, "gates that could not fail"). This copies the working
# tree into a scratch git repo, breaks ONE thing per case, and demands that the
# gate goes red, naming the thing. Every file the gate requires is removed once;
# every rule it states is broken once; and the exceptions it allows (the adapted
# transport's own SPDX line, the staging constant's own file, the generated
# catalogue's named exemption) are checked in BOTH directions.
#
# LOCAL-ONLY: it is not a ci.yml job. CI runs the gate itself; this script is the
# proof that the gate can fail. If it is ever promoted to a job it joins
# required-checks `needs:` and tools/verify-local.sh's header in the SAME PR.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

GATE_REL="tools/gate-licence-files.sh"
HOLDER="Copyright 2025, TMKR Global, LLC"
SPDX="// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception"
SPDX_MIT="// SPDX-License-Identifier: MIT AND Apache-2.0 WITH LLVM-exception"
TRANSPORT="Services/CWinINetHttpService.mqh"
UPSTREAM="Copyright (c) 2023-2024 Geraked"
GEN="Core/CSDKErrorCatalog.generated.mqh"

WORK="$(mktemp -d)" || exit 1
trap 'rm -rf "$WORK"' EXIT

# The base copy: every tracked file plus every untracked-but-not-ignored one, so the
# proof runs on the tree about to be committed, not on the last commit.
BASE="$WORK/base"
mkdir -p "$BASE"
git ls-files -z --cached --others --exclude-standard | tar -c --null -T - -f - | tar -x -C "$BASE" || {
  echo "ERROR: could not copy the tree."; exit 1; }
if [ ! -f "$BASE/$GATE_REL" ]; then
  echo "FAIL: $GATE_REL does not exist (nothing to red-prove)."
  exit 1
fi
(
  cd "$BASE" || exit 1
  git -c core.hooksPath=/dev/null init -q . \
    && git -c core.hooksPath=/dev/null add -A >/dev/null 2>&1
) || { echo "ERROR: could not make the scratch repo."; exit 1; }

FAILS=0
CASES=0

# run_case <name> <expect: green|red> <needle-in-output|-> <mutation shell snippet, run in the copy>
run_case() {
  local name="$1" expect="$2" needle="$3" mutate="$4"
  local dir="$WORK/case-$CASES" out rc
  CASES=$((CASES + 1))
  cp -R "$BASE" "$dir" || { echo "ERROR: copy failed"; FAILS=$((FAILS + 1)); return; }
  ( cd "$dir" && eval "$mutate" && git -c core.hooksPath=/dev/null add -A >/dev/null 2>&1 ) \
    || { echo "FAIL  $name — the mutation itself failed"; FAILS=$((FAILS + 1)); return; }
  out="$(cd "$dir" && bash "$GATE_REL" 2>&1)"
  rc=$?
  if [ "$expect" = "green" ]; then
    if [ "$rc" -eq 0 ]; then
      printf '  ok    %s\n' "$name"
    else
      printf 'FAIL    %s — expected the gate GREEN, it exited %s:\n%s\n' "$name" "$rc" "$out"
      FAILS=$((FAILS + 1))
    fi
    return
  fi
  if [ "$rc" -eq 0 ]; then
    printf 'FAIL    %s — the gate stayed GREEN on a broken tree\n' "$name"
    FAILS=$((FAILS + 1))
  elif [ "$needle" != "-" ] && ! printf '%s' "$out" | grep -qF -- "$needle"; then
    printf 'FAIL    %s — red, but its message never says %q:\n%s\n' "$name" "$needle" "$out"
    FAILS=$((FAILS + 1))
  else
    printf '  ok    %s\n' "$name"
  fi
}

echo "--- the unbroken tree"
run_case "baseline is green"                          green -  ':'

echo "--- every file the gate requires, removed once"
run_case "LICENSE removed"                            red "LICENSE"                  'rm LICENSE'
run_case "THIRD-PARTY-NOTICES.md removed"             red "THIRD-PARTY-NOTICES.md"   'rm THIRD-PARTY-NOTICES.md'
run_case "tools/licence.sha256 removed"               red "licence.sha256"           'rm tools/licence.sha256'

echo "--- every rule, broken once"
run_case "LICENSE edited (sha256 differs from the pin)" red "sha256"                 'printf " " >> LICENSE'
run_case "notice file lacks the upstream copyright line" red "$UPSTREAM"             "grep -vF '$UPSTREAM' THIRD-PARTY-NOTICES.md > n.tmp; mv n.tmp THIRD-PARTY-NOTICES.md"
run_case "transport header lacks the upstream line"   red "Services/CWinINetHttpService.mqh" "grep -vF '$UPSTREAM' Services/CWinINetHttpService.mqh > t.tmp; mv t.tmp Services/CWinINetHttpService.mqh"
run_case "a tracked .mqh lacks the SPDX line"         red "Utils/CSDKLogger.mqh"     "grep -vF '$SPDX' Utils/CSDKLogger.mqh > t.tmp; mv t.tmp Utils/CSDKLogger.mqh"
run_case "a header still names another holder"        red "TMR_Platform.mqh"         "sed 's/$HOLDER/Copyright 2025, Somebody Else/' TMR_Platform.mqh > t.tmp; mv t.tmp TMR_Platform.mqh"
run_case "a header still carries the old year"        red "Models/CFinalStats.mqh"   "sed 's/$HOLDER/Copyright 2024, TMKR Global, LLC/' Models/CFinalStats.mqh > t.tmp; mv t.tmp Models/CFinalStats.mqh"
run_case "a header carries a second SPDX line"        red "Utils/CSDKLogger.mqh"     "awk -v s='$SPDX_MIT' 'NR==7{print s} {print}' Utils/CSDKLogger.mqh > t.tmp; mv t.tmp Utils/CSDKLogger.mqh"
run_case "a tracked file says All rights reserved"    red "docs/QUICK_START.md"      'printf "\nAll rights reserved.\n" >> docs/QUICK_START.md'
run_case "...in any case"                             red "docs/QUICK_START.md"      'printf "\nALL RIGHTS RESERVED.\n" >> docs/QUICK_START.md'
run_case "a document names the staging host"          red "docs/QUICK_START.md"      'printf "\nhttps://api.staging.themarketrobo.com\n" >> docs/QUICK_START.md'
run_case "a header names the staging host"            red "Core/CSDKContext.mqh"     'printf "// https://api.staging.themarketrobo.com\n" >> Core/CSDKContext.mqh'

echo "--- the allowed exceptions, in both directions"
run_case "the transport's SPDX line names only our licence" red "$SPDX_MIT"          "sed 's|^$SPDX_MIT\$|$SPDX|' $TRANSPORT > t.tmp; mv t.tmp $TRANSPORT"
run_case "the transport carries no SPDX line"         red "$TRANSPORT"               "grep -vF '$SPDX_MIT' $TRANSPORT > t.tmp; mv t.tmp $TRANSPORT"
run_case "...and no other header may carry that line" red "Services/Json.mqh"        "sed 's|^$SPDX\$|$SPDX_MIT|' Services/Json.mqh > t.tmp; mv t.tmp Services/Json.mqh"
run_case "the staging constant's own file may name the host" green -                 'printf "// https://api.staging.themarketrobo.com\n" >> Core/CSDKConstants.mqh'
run_case "the generated catalogue is exempt from the SPDX rule" green -               "grep -vF '$SPDX' $GEN > t.tmp; mv t.tmp $GEN"
run_case "...and the exemption must go once it carries the line" red "$GEN"          "awk -v s='$SPDX' 'NR==8{print s} {print}' $GEN > t.tmp; mv t.tmp $GEN"

echo
if [ "$FAILS" -ne 0 ]; then
  echo "RESULT: FAIL — $FAILS of $CASES red-proof cases did not behave."
  exit 1
fi
echo "RESULT: PASS — $CASES red-proof cases behave."
exit 0
