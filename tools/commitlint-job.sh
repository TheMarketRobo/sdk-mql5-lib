#!/usr/bin/env bash
# commitlint-job.sh — the one step of the CI job named `commitlint`: it lints what LANDS.
# (hub plan delivery-gates-2026-12, D-3. Template: hub owns the master copy at
# scripts/templates/commitlint-job.sh; every repository copies it VERBATIM and compares the two
# in its verify:local. Fix a bug in hub's copy, then re-copy. The list: scripts/templates/README.md)
#
# ── WHAT IT LINTS ────────────────────────────────────────────────────────────────────
#   pull_request…     the pull request's TITLE, which a squash merge makes the subject: as it is,
#                     and with the " (#123)" that GitHub's own squash adds to it
#   any other event   the message of the checked-out commit: on a push to main, what landed
#   by hand           HEAD's message, or the title you pass: PR_TITLE='feat: …' bash <this file>
# Never a range. A branch's own commits do not land, so a Dependabot body over 100 columns or a
# "wip" on a branch is no reason to refuse the merge. The commit-msg hook judges those as they
# are written. Git's own words for a merge or a revert pass: commitlint skips them by itself, as
# the hook does.
#
# ── HOW A WORKFLOW CALLS IT ──────────────────────────────────────────────────────────
#       - name: Lint the title, or the landed commit
#         env:
#           PR_TITLE: ${{ github.event.pull_request.title }}
#         run: bash scripts/commitlint-job.sh
# The title is anybody's text, so it travels through `env:` and never inside `run:`. The job needs
# Node and a checkout; the default depth of one commit is enough.
#
# Reads: PR_TITLE (required on a pull request) · GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_ACTIONS and
# RUNNER_TEMP (Actions sets all four) · the repository's ONE commitlint config, in the root,
# scripts/ or tools/. A second config is an error, because it is a second answer to the same
# question.
# Exit: 0 = fine · 1 = commitlint refused the message · 2 = it could not judge, which is no pass

set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

cannot() { echo "::error title=commitlint could not judge::$*"; exit 2; }

[ $# -eq 0 ] || cannot "commitlint-job.sh takes no argument (got: $*). It never lints a range."
ROOT="$(git rev-parse --show-toplevel)" || cannot "this is not a git checkout."
cd "$ROOT" || cannot "cannot enter $ROOT."

configs=()
for f in commitlint.config.* .commitlintrc* scripts/commitlint.config.* tools/commitlint.config.*; do
  [ -f "$f" ] && configs+=("$f")
done
[ "${#configs[@]}" -eq 1 ] ||
  cannot "a repository keeps ONE commitlint config, and this one has ${#configs[@]}: ${configs[*]-none}."

event="${GITHUB_EVENT_NAME:-}"
if [ -z "$event" ] && [ -n "${PR_TITLE:-}" ]; then event=pull_request; fi

case "$event" in
  pull_request*)
    [ -n "${PR_TITLE:-}" ] ||
      cannot "PR_TITLE is empty on a pull request. Pass github.event.pull_request.title through env:." ;;
  *)
    landed="$(git log -1 --format=%B)" || cannot "git cannot read the message of HEAD." ;;
esac

work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/commitlint.XXXXXXXXXXXX")" || cannot "no temporary directory."
trap 'rm -rf "$work"' EXIT

# Installed outside the repository, beside a copy of the config: commitlint resolves `extends` from
# the config's own directory, and the repository's dependencies stay as they are. Without --prefix,
# npm would install into the nearest parent directory that holds a node_modules.
config="$work/$(basename "${configs[0]}")"
cp "${configs[0]}" "$config" || cannot "cannot copy ${configs[0]}."
(cd "$work" && npm install --prefix "$work" --no-save --no-audit --no-fund --ignore-scripts --loglevel=error \
  @commitlint/cli@19 @commitlint/config-conventional@19) || cannot "npm could not install commitlint."
[ -x "$work/node_modules/.bin/commitlint" ] || cannot "npm installed no commitlint."

# lint <what> <message> <how to clear a refusal>
lint() {
  local rc=0 token="${work##*.}"
  echo "commitlint reads $1, by ${configs[0]}:"
  # Through files, not pipes: node can exit before a pipe has taken all it printed (hub #264).
  printf '%s\n' "$2" >"$work/message"
  "$work/node_modules/.bin/commitlint" --config "$config" --verbose \
    <"$work/message" >"$work/log" 2>&1 || rc=$?
  # The log repeats the message, and a line of it may be a runner command (`::add-mask::…`).
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::stop-commands::$token"
  printf '%s\n' "$(cat "$work/log")"
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::$token::"
  [ "$rc" -eq 0 ] || { echo "::error title=commitlint refused $1::$3"; exit 1; }
}

again="Then push a commit or close and reopen the pull request. A re-run reads the old title."
case "$event" in
  pull_request*)
    lint "the pull request title" "$PR_TITLE" "Edit the title. $again"
    if [[ "${GITHUB_REF:-}" =~ ^refs/pull/([0-9]+)/ ]]; then
      number=" (#${BASH_REMATCH[1]})"
      lint "the title as GitHub's squash lands it" "$PR_TITLE$number" \
        "The squash adds \"$number\" to the title, and that is what lands. Shorten the title. $again"
    fi ;;
  '')
    lint "the message of commit $(git rev-parse --short HEAD)" "$landed" \
      "Reword it with git commit --amend, or lint the title you will merge with: PR_TITLE='...'." ;;
  *)
    lint "the message of commit $(git rev-parse --short HEAD)" "$landed" \
      "It has landed, so this run stays red. Lint the next squash subject and body before the merge." ;;
esac
