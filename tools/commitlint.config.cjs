// The one commitlint config. CI's `commitlint` job lints what lands with it (tools/commitlint-job.sh),
// and the commit-msg hook takes its types from the list below (.githooks/commit-msg).
// The types are @commitlint/config-conventional's own, written out so the hook can read them.
module.exports = {
  extends: ["@commitlint/config-conventional"],
  rules: {
    'type-enum': [2, 'always', [
      'build', 'chore', 'ci', 'docs', 'feat', 'fix', 'perf', 'refactor', 'revert', 'style', 'test',
    ]],
  },
};
