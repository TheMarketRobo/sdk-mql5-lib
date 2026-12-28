#!/usr/bin/env bash
# tools/verify-local.sh — LOCAL MIRROR of this repo's required CI checks.
# (ci-cd-hardening P13; this repo had no CI and no verb before it. Ledger L-7.)
#
# Why tools/ and not the fleet-standard scripts/: consistency with the wrapper repo
# `mql5-sample-lib`, which CANNOT have a lowercase `scripts/` — it tracks the MetaTrader
# data-folder directory `Scripts/`, and on case-insensitive dev machines
# (core.ignorecase=true) `git add scripts/…` case-folds into it and silently stages
# nothing. This repo has no such collision, but the two trees are read together often
# enough that one path is worth more than one saved footnote.
#
# CI source of truth: .github/workflows/ci.yml (workflow "CI").
# The single ruleset-required context is its aggregator job:
#
#   required-checks -> needs: [sdk-tls-flags, secret-defaults, commitlint]
#
# Mapping — one local gate per required job:
#
#   | CI job          | Local gate                                                      |
#   |-----------------|-----------------------------------------------------------------|
#   | sdk-tls-flags   | TWO steps, as ci.yml runs them, each THE SAME SCRIPT:           |
#   |                 | tools/gate-sdk-tls-flags.sh, then                               |
#   |                 | tools/test-session-lifecycle.sh (the SDK run through the life   |
#   |                 | of a session, both dialects, in a simulated terminal against a  |
#   |                 | test server). The second is a gate of its own here,             |
#   |                 | session-lifecycle: NOTE where clang++ or python3 is missing.    |
#   |                 | On the runner that is a failure. A second STEP, not a job: no   |
#   |                 | new required context exists.                                    |
#   | secret-defaults | TWO steps, as ci.yml runs them, each THE SAME SCRIPT:           |
#   |                 | tools/gate-secret-defaults.sh, then tools/gate-licence-files.sh |
#   |                 | (gap 17 B2: LICENSE matches tools/licence.sha256, the notice    |
#   |                 | file names the upstream copyright, every header carries         |
#   |                 | its SPDX line, no old rights-reserved line, no staging host in  |
#   |                 | any file but Core/CSDKConstants.mqh). A second STEP, not a job: |
#   |                 | no new required context exists.                                 |
#   | commitlint      | gate_commitlint() — the same packages ci.yml installs           |
#   |                 | (@commitlint/cli@19 + @commitlint/config-conventional@19) in a  |
#   |                 | throwaway dir, config pinned at tools/commitlint.config.cjs      |
#   |                 | (file-form of ci.yml's "-x @commitlint/config-conventional"),    |
#   |                 | linting merge-base(origin/main)..HEAD (the PR range). An EMPTY   |
#   |                 | range reports NOTE, never PASS — see gate 0 below.               |
#
# NOT MIRRORED — local-only, and labelled as such on purpose:
#
#   | gate 0          | the three copied templates are byte-identical to hub's masters. |
#   | commit-msg-hook | red-proves .githooks/commit-msg: a bad subject must be REFUSED   |
#   |                 | and a good one accepted. "The file exists" is a claim every      |
#   |                 | uninstalled hook in this fleet could also make.                 |
#   | workflow-lint   | tools/lint-workflows.sh (actionlint + zizmor vs the committed    |
#   |                 | baseline). Deliberately NOT a CI job: installing zizmor on a     |
#   |                 | runner costs more billed minutes per PR than this repo's entire  |
#   |                 | gate matrix, and ../../../.claude/rules/local-verification.md    |
#   |                 | already makes running it on every workflow edit a standing local |
#   |                 | duty. ⚠️ If it is ever promoted to a CI job it joins             |
#   |                 | required-checks `needs:` and this header in the SAME PR.        |
#   | session-        | tools/test-session-continuity.sh (#38, #39): a heartbeat a 409  |
#   | continuity      | or a 5xx refused is sent again with its change results, a 409   |
#   |                 | changing only its sequence; a session started before the first |
#   |                 | quote gets its start at that quote, so final_stats counts its   |
#   |                 | trades. Structural, local-only, like final-stats.               |
#   | final-stats     | tools/test-final-stats.sh — T-55b (trade-feature-wave-1 P18):   |
#   |                 | POST /robot/end sends the contract's {reason, final_stats}, and |
#   |                 | final_stats.total_trades is the session's closed-deal count.    |
#   |                 | A structural read of the headers: no MQL compiler or terminal   |
#   |                 | runs on a laptop or a runner. Local-only because it is not a    |
#   |                 | ci.yml job; promoting it joins required-checks `needs:`.        |
#   | sdk-identity    | tools/test-sdk-identity.sh (SDK v1.5.0): one version — the      |
#   |                 | define is the only place it is written, the WinINet user agent  |
#   |                 | and /robot/start's "sdk_version" read it; a started robot shows |
#   |                 | MAGIC_NUMBER_IN_USE as a user error; the default log level is   |
#   |                 | TMKR_LOG_ERROR; every macro and function of the headers has an  |
#   |                 | SDK name. Structural, local-only, like final-stats.             |
#   | deal-reporting  | tools/test-deal-reporting.sh (SDK v1.6.0): the trade report,    |
#   |                 | run rather than read. tools/simulator/ translates the SDK to    |
#   |                 | C++ and runs both dialects in a simulated terminal: without the |
#   |                 | server's switch a heartbeat is v1.5.0's, byte for byte; with    |
#   |                 | it, every deal is sent until the server acknowledges it.        |
#   |                 | Local-only; NOTE where clang++ or python3 is missing.           |
#   | session-state   | tools/test-session-state.sh (SDK v1.7.1): the session an        |
#   |                 | indicator keeps for its next load, run in the same simulator:   |
#   |                 | the next load goes on in it, only its API key opens the file,   |
#   |                 | and an older build's files are taken over. Local-only; NOTE     |
#   |                 | where clang++ or python3 is missing.                            |
#   | docs            | tools/test-docs.sh: README.md and docs/ say what the headers    |
#   |                 | do: names and values, the TMR_SDK_DISABLED switch, every public |
#   |                 | method in the reference, include paths, quoted messages, links, |
#   |                 | and after which times the SDK tries again and gives up.         |
#   |                 | Local-only.                                                     |
#   | licence-redproof| tools/test-gate-licence-files.sh: breaks one thing at a time in |
#   |                 | a scratch copy (each required file removed once, each rule      |
#   |                 | broken once, the allowed exceptions in both directions) and     |
#   |                 | demands the licence gate go red with the right message. Local-  |
#   |                 | only: it is the gate's own test, not a CI job.                  |
#
# One Δ no local mirror can close, in the other direction from the wrapper's: the
# wrapper runs the same two source gates over the union of both trees, at the sha its
# gitlink pins. Green here does not mean green there — bump the pointer and let the
# wrapper's own PR say so.
#
# MAINTENANCE CONTRACT: if ci.yml's required-checks `needs:` list changes, or a mirrored
# step's commands change, update this header, .github/required-checks.snapshot
# (`bash ../../../scripts/gen-required-checks-snapshot.sh
#   mql5-sample-lib/Include/themarketrobo .github/workflows/ci.yml`) and CLAUDE.md in
# the SAME PR.
#
# All gates run even when one fails; per-gate PASS/FAIL/NOTE summary at the end;
# exit non-zero if any gate failed.

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

# shellcheck source=tools/lib/verify-local-gate0.sh
. "$ROOT/tools/lib/verify-local-gate0.sh"

# The hub tree, reached from mql5-sample-lib/Include/themarketrobo. Absent in a
# standalone clone of this repo, which gate0_assert_template reports as a NOTICE rather
# than a failure — CI's hub-side guards assert the templates anyway.
HUB="$ROOT/../../.."

# ---------------------------------------------------------------------------
# Gate 0 — template integrity. No lockfile check: this repo has no package manifest
# (the commitlint packages are installed by version into a throwaway dir).
# ---------------------------------------------------------------------------
gate_gate0() {
  local rc=0
  gate0_assert_template tools/lint-workflows.sh         "$HUB/scripts/templates/lint-workflows.sh" || rc=1
  gate0_assert_template tools/commit-msg.sh             "$HUB/scripts/templates/commit-msg.sh"     || rc=1
  gate0_assert_template tools/lib/verify-local-gate0.sh "$HUB/scripts/lib/verify-local-gate0.sh"   || rc=1
  return $rc
}

# ---------------------------------------------------------------------------
# Gates 1-2 — mirror of ci.yml jobs sdk-tls-flags and secret-defaults. Each is THE SAME
# SCRIPT the workflow runs, so this mirror cannot drift from CI by transcription.
# Each job has two steps in ci.yml, so both run here and BOTH always run: a red first
# step must not hide the second's verdict.
# ---------------------------------------------------------------------------
gate_sdk_tls_flags()     { bash "$ROOT/tools/gate-sdk-tls-flags.sh"; }
gate_session_lifecycle() { bash "$ROOT/tools/test-session-lifecycle.sh"; }
gate_secret_defaults() {
  local rc=0
  bash "$ROOT/tools/gate-secret-defaults.sh" || rc=1
  bash "$ROOT/tools/gate-licence-files.sh"   || rc=1
  return $rc
}

# ---------------------------------------------------------------------------
# Gate 3 — mirror of ci.yml job: commitlint
# ---------------------------------------------------------------------------
gate_commitlint() {
  # nvm is not sourced in non-interactive shells (hub-wide trap) — extend PATH with the
  # pinned node before declaring npm missing.
  command -v npm >/dev/null 2>&1 || PATH="$HOME/.nvm/versions/node/v24.13.1/bin:$PATH"
  if ! command -v npm >/dev/null 2>&1; then
    echo "ERROR: npm not found on PATH (commitlint needs Node — CI uses Node 24)."
    return 1
  fi

  # An EMPTY range is a NOTICE, never a PASS: `commitlint --from X --to X` exits 0
  # because there is nothing to lint, and reporting PASS from that claims a gate ran
  # when nothing did. rc 3 propagates to the runner as NOTE.
  gate0_commitlint_range origin/main
  local range_rc=$?
  [ "$range_rc" -eq 0 ] || return "$range_rc"

  local base tmp rc
  base="$(git merge-base origin/main HEAD)" || return 1
  tmp="$(mktemp -d)" || return 1
  echo "linting range: ${base}..HEAD"
  echo "installing @commitlint/cli@19 + @commitlint/config-conventional@19 (throwaway: $tmp)"
  if ! (cd "$tmp" && npm install --no-save --no-audit --no-fund --loglevel=error \
        @commitlint/cli@19 @commitlint/config-conventional@19); then
    rm -rf "$tmp"
    echo "ERROR: npm install of commitlint failed."
    return 1
  fi
  # The pinned config is copied NEXT TO the throwaway node_modules so its `extends`
  # resolves against the packages installed there.
  cp "$ROOT/tools/commitlint.config.cjs" "$tmp/commitlint.config.cjs" || { rm -rf "$tmp"; return 1; }
  "$tmp/node_modules/.bin/commitlint" --config "$tmp/commitlint.config.cjs" \
    --from "$base" --to HEAD --verbose
  rc=$?
  rm -rf "$tmp"
  return $rc
}

# ---------------------------------------------------------------------------
# commit-msg hook — RED-PROVED, not merely present (ledger L-13).
#
# Wiring is reported separately and does NOT fail: a fresh clone has not run
# `bash tools/install-hooks.sh` yet, and reporting that as a broken gate would train
# people to ignore this line.
# ---------------------------------------------------------------------------
gate_commit_msg_hook() {
  local hook="$ROOT/.githooks/commit-msg" tmp rc=0
  [ -f "$hook" ] || { echo "ERROR: $hook is missing."; return 1; }

  tmp="$(mktemp -d)" || return 1

  printf 'Bump thing from 1 to 2\n' > "$tmp/bad-subject"
  if bash "$hook" "$tmp/bad-subject" >/dev/null 2>&1; then
    echo "ERROR: the hook ACCEPTED a non-conventional subject ('Bump thing from 1 to 2')."
    echo "       That is the Dependabot default subject, which commitlint rejects — the"
    echo "       hook is not doing the one job it exists for."
    rc=1
  else
    echo "  refused a non-conventional subject                    ok"
  fi

  { printf 'fix: a legitimate subject\n\n'
    printf 'This body line is deliberately longer than one hundred columns so that the hook has something real to refuse.\n'
  } > "$tmp/long-body"
  if bash "$hook" "$tmp/long-body" >/dev/null 2>&1; then
    echo "ERROR: the hook ACCEPTED a body line over 100 columns — the rule whose failure"
    echo "       presents fleet-wide as 'CI was green and nothing shipped'."
    rc=1
  else
    echo "  refused a body line over 100 columns                  ok"
  fi

  printf 'fix(ci): a subject this repo should accept\n' > "$tmp/good"
  if bash "$hook" "$tmp/good" >/dev/null 2>&1; then
    echo "  accepted a well-formed conventional subject           ok"
  else
    echo "ERROR: the hook REFUSED a well-formed subject. A hook that refuses everything is"
    echo "       worse than none: the next commit is made with --no-verify and stays that way."
    bash "$hook" "$tmp/good"
    rc=1
  fi

  rm -rf "$tmp"

  local hp
  hp="$(git config core.hooksPath 2>/dev/null || true)"
  if [ "$hp" = ".githooks" ]; then
    echo "  wiring: core.hooksPath=.githooks                      installed"
  else
    echo "  wiring: NOTICE — core.hooksPath='${hp:-unset}' in THIS checkout, so git will not"
    echo "          run the hook here. The hook itself is proven above. Install with:"
    echo "          bash tools/install-hooks.sh"
  fi
  return $rc
}

# ---------------------------------------------------------------------------
# workflow-lint — actionlint + zizmor against the committed baseline. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_workflow_lint() { bash "$ROOT/tools/lint-workflows.sh"; }

# ---------------------------------------------------------------------------
# session-continuity — a refused heartbeat, a start before the first quote. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_session_continuity() { bash "$ROOT/tools/test-session-continuity.sh"; }

# ---------------------------------------------------------------------------
# final-stats — T-55b, the end-of-session contract read from the headers. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_final_stats() { bash "$ROOT/tools/test-final-stats.sh"; }

# ---------------------------------------------------------------------------
# sdk-identity — one version, the start warning, the quiet default. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_sdk_identity() { bash "$ROOT/tools/test-sdk-identity.sh"; }

# ---------------------------------------------------------------------------
# deal-reporting — the trade report, both dialects in a simulated terminal. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_deal_reporting() { bash "$ROOT/tools/test-deal-reporting.sh"; }

# ---------------------------------------------------------------------------
# session-state — an indicator's saved session, both dialects in a simulated terminal. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_session_state() { bash "$ROOT/tools/test-session-state.sh"; }

# ---------------------------------------------------------------------------
# docs — the documents say what the headers do. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_docs() { bash "$ROOT/tools/test-docs.sh"; }

# ---------------------------------------------------------------------------
# licence-redproof — the licence gate's own test: one break at a time. LOCAL-ONLY.
# ---------------------------------------------------------------------------
gate_licence_redproof() { bash "$ROOT/tools/test-gate-licence-files.sh"; }

# ---------------------------------------------------------------------------
# Runner — run ALL gates, summarize, exit non-zero on any failure
# ---------------------------------------------------------------------------
OVERALL=0
SUMMARY=""

run_gate() { # <display-name> <function>
  local name="$1" fn="$2" t0 rc dt verdict
  printf '\n=== gate: %s ===\n' "$name"
  t0=$SECONDS
  "$fn"
  rc=$?
  dt=$(( SECONDS - t0 ))
  # rc 3 is a NOTICE: the gate had nothing to lint, or a tool it needs is not installed. That is
  # neither a pass nor a failure. Printing it as its own verdict is the point — a summary that says
  # PASS for a gate that examined nothing is the defect this whole file guards against.
  case "$rc" in
    0) verdict="PASS" ;;
    3) verdict="NOTE" ;;
    *) verdict="FAIL"; OVERALL=1 ;;
  esac
  SUMMARY="${SUMMARY}$(printf '  %-26s %-4s %3ss' "$name" "$verdict" "$dt")
"
}

run_gate "gate0"            gate_gate0
run_gate "sdk-tls-flags"    gate_sdk_tls_flags
run_gate "session-lifecycle" gate_session_lifecycle
run_gate "secret-defaults"  gate_secret_defaults
run_gate "commitlint"       gate_commitlint
run_gate "commit-msg-hook"  gate_commit_msg_hook
run_gate "workflow-lint"    gate_workflow_lint
run_gate "session-continuity" gate_session_continuity
run_gate "final-stats"      gate_final_stats
run_gate "sdk-identity"     gate_sdk_identity
run_gate "deal-reporting"   gate_deal_reporting
run_gate "session-state"    gate_session_state
run_gate "docs"             gate_docs
run_gate "licence-redproof" gate_licence_redproof

printf '\n=== verify-local summary (required-checks mirror + local-only gates) ===\n%s' "$SUMMARY"
printf '  NOTE = the gate had nothing to examine or could not run here (never counted as a pass).\n'
if [ "$OVERALL" -ne 0 ]; then
  echo "RESULT: FAIL — at least one required gate did not pass."
  exit 1
fi
echo "RESULT: PASS — all required gates green."
exit 0
