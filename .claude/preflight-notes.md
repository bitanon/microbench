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
| API docs | `dart doc --output build/doc` must report 0 warnings and the four category pages under `build/doc/topics/` | a doc comment, `{@category}` or `dartdoc_options.yaml` changed |
| self-benchmark | `dart run microbench --full --save=build/harness.jsonl benchmark/harness_benchmark.dart`, then `dart run microbench diff build/harness-0.9.2.jsonl build/harness.jsonl` | `lib/` changed outside the runner and its commands; idle machine only, one benchmark at a time |

CI enforces the 100% coverage here.

## Self-benchmark

Code that a benchmark program can reach is compiled into it, so it can slow
the measured code even when it runs outside the timed batches. No row may
regress beyond its margin against the baseline. Code placement alone moves
a tight AOT loop by 10-40% between builds: when rows the change cannot
affect move too, compile both sides with
`dart compile exe --extra-gen-snapshot-options=--align-all-loops` to
confirm. A method row in "Typed calls" that falls far behind its `function`
row (0.9.0 lost 2-3x) means the change made a dynamic call to that
method's name. The baseline
`build/harness-0.9.2.jsonl` is not committed. If it is lost, measure it
again in a scratch worktree of tag `v0.9.2` with this benchmark file copied
in. Never stash or check out the working tree for it.

## On failure

- **vm passes, node fails:** a large `pow` of ints also differs on node.
  Tests that need `dart:io` use `@TestOn('vm')`.
- **A rendering test fails:** expected tables are exact. Compare line by line;
  never loosen an exact `expect` to `contains` to make it pass.
- **A timing test is flaky:** use the fixed `Measurement`s and
  `FixedBenchmark` from `test/utils.dart` instead of real timing for anything
  that ranks or renders. Only the timing-loop tests measure for real, and they
  assert counts and lower bounds, never speeds.
