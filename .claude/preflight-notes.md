# Preflight: notes for microbench

Read with the shared `preflight` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/preflight/SKILL.md>,
or `../agent-skills/plugins/dart/skills/preflight/SKILL.md`). These notes win
where the two disagree.

## Commands

| Gate | Command | When |
|---|---|---|
| examples | `for f in example/*.dart; do MICROBENCH_ARGS=--quick dart run "$f" \|\| break; done` (every one must exit 0) | always |
| integration | `sh scripts/test_integration.sh` (VM and dart2js on node; SKIPPED web half with reason if node is missing), then `dart run tool/check_integration_api.dart` | `test_integration/` or `lib/`'s public API changed |
| executable | `dart run bin/microbench.dart help` | `bin/` or `lib/src/cli/` changed |

CI enforces the 100% coverage here.

## On failure

- **vm passes, node fails:** a large `pow` of ints also differs on node.
  Tests that need `dart:io` use `@TestOn('vm')`.
- **A rendering test fails:** expected tables are exact. Compare line by line;
  never loosen an exact `expect` to `contains` to make it pass.
- **A timing test is flaky:** use the fixed `Measurement`s and
  `FixedBenchmark` from `test/utils.dart` instead of real timing for anything
  that ranks or renders. Only the timing-loop tests measure for real, and they
  assert counts and lower bounds, never speeds.
