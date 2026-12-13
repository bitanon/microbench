# Testing: notes for microbench

Read with the shared `testing` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/testing/SKILL.md>,
or `../agent-skills/plugins/dart/skills/testing/SKILL.md`). These notes add only
what it cannot know, and win where the two disagree.

## Layout

The skill's layout, with these folders:

```text
test/
  <feature>_test.dart   one per public feature, named after its lib/src file
                        (benchmark, comparison, measurement, suite, ...)
  run_main_test.dart    microbench's web-safe options; run_main_io_test.dart
                        the native ones (--processes, --progress, --out)
  command_test.dart     the executable: run, diff, help (VM)
  runner_test.dart      planRun, findBenchmarks, runBenchmarks (VM)
  core/                 internals behind the API: the engine, progress
  platform/             lib/src/platform twins: platform_io_test.dart (VM),
                        platform_web_test.dart (node and wasm)
  utils.dart            web-safe helpers: options, fixed(), FixedBenchmark,
                        sampleSuites(), oneColumn(), closures(),
                        TsvRenderer, spin()
  io_utils.dart         VM-only helpers: temp and build folders, savedCell()
  fixtures/             code from elsewhere, kept as its header says:
                        harness_template.dart is benchmark_harness's
                        template with only its import changed, which
                        harness_test.dart runs; never edit its code
```

- **Groups** are named after the class or function (`'Measurement.pooled'`,
  `'Comparison.parseAll rejection'`).

## Specifics

- **References:** a statistic's textbook formula, or an independent tool
  (Python's `statistics`, `scipy.stats`), with the command or values in a
  comment.
- **Exact output:** anything that renders or ranks is tested with fixed
  `Measurement`s from `test/utils.dart`, never with timed runs.
- **The timing loop** (`lib/src/engine.dart`) is proven by twin
  benchmarks on AOT and JIT, as `guides/how-it-works.md` describes; its
  invariants are listed in `AGENTS.md`.
- **Coverage:** CI enforces 100%. The existing `coverage:ignore` blocks
  (a real terminal, child processes, web-only branches, `_keepAlive`) are
  approved.
