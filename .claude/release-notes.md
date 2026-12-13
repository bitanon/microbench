# Release: notes for microbench

Read with the shared `release` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/release/SKILL.md>,
or `../agent-skills/plugins/dart/skills/release/SKILL.md`). These notes win
where the two disagree.

- **Branch:** `main`. **Package:** `microbench`. No README install
  snippet; the diff stat also covers `bin/`.
- **Upstream:** none.
- **Automated publishing** must be on in the pub.dev package admin page
  (repository `bitanon/microbench`, tag pattern `v{{version}}`), or the
  publish step fails. A version already on pub.dev (0.1.0 was published by
  hand) is skipped by that step; the GitHub release is still created.
- **Version:** from 1.0.0, major also for a removed executable option or a
  changed output format users may parse (JSON keys, text layout); minor for
  a new metric, renderer or option.
- **Two places:** set the version in `pubspec.yaml` and in `packageVersion`
  (`lib/src/version.dart`) in the same commit; a test fails while they
  differ.
- **CHANGELOG style:** the `commit-and-changelog` skill.
- **Downstream:** hashlib, cipherlib and convertlib use microbench under
  `dev_dependencies`. Bump them only if the release breaks them or they
  need a new feature; then run their benchmark entry point once with quick
  options or their `preflight`. A dev-dependency bump needs no CHANGELOG
  entry and no release there.
