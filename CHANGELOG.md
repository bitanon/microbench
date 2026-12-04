# _next_

- Preserve each group's baseline when filtering rows and reloading reports.
- Match diff cells by their individual labels and report duplicate paths.
- Accept indented JSON reports alongside compact JSON and JSON Lines.
- Run every session teardown and preserve the first failure.
- Continue with other benchmark targets when a process cannot start.

# 0.3.1

- A benchmark whose batches outlast the whole `duration` (runs of seconds)
  now sits out the remaining rounds, as before rounds existed, instead of
  running at least one batch in every round.

# 0.3.0

- **Breaking Changes**: `dart run microbench` with no command now runs the
  benchmarks under `benchmark/` instead of printing usage (exit code 64),
  and a first word that is not a command is taken as a path; `runMain`
  keeps settings from an enclosing `BenchmarkSettings.apply` that its
  arguments do not override.
- `runSuite(args, body)`: command-line options for benchmarks declared with
  `benchmark()` and `group()`.
- Benchmarks declared in a plain `void main()` read options from the
  `MICROBENCH_ARGS` environment variable, which `dart run microbench`
  now sets, so `dart run microbench <file> -- --quick` works without
  `runSuite`.
- `runMain` takes any setting its arguments leave out from an enclosing
  `BenchmarkSettings.apply`.
- Warmup no longer runs for tens of seconds when a run is shorter than a
  clock tick: it is timed on one running stopwatch instead of a sum of
  per-run readings that rounded to 0.
- `dart run microbench` runs benchmarks without the `run` command name,
  which stays as an alias.

# 0.2.0

- **Breaking Changes**: text tables mark noise with `(≈ same)` and end with
  warnings; Markdown and HTML cells may end with `≈`; `Measurement` JSON
  gains `sampleMicros`; comparisons measure their rows in alternating
  rounds, so timings shift slightly from 0.1.0.
- `compare` and `matrix`: comparison tables from maps of closures, sync or
  async.
- `package:microbench/suite.dart`: `benchmark()` and `group()`, declared
  like `package:test` and run automatically.
- `runMain(args, body)`: `--quick`, `--thorough`, `--filter`, `--format`,
  `--out`, `--verify`, `--save`, `--baseline` and `--threshold` for any
  benchmark program, through zone-scoped `BenchmarkSettings`.
- Rows of a column are measured in alternating rounds (A B B A);
  `BenchmarkOptions.rounds` and `BenchmarkOptions.thorough`. `measureAll`
  measures a list of benchmarks this way.
- Significance: `Measurement` keeps its samples (`sampleMicros`,
  `meanMicros`, `stdDevMicros`, `cv`); cells whose difference fails a
  Mann-Whitney U test (`mannWhitneyP`, `runComparison(alpha:)`) are marked
  `≈`, also in `measureDiff`.
- Warnings below tables for runs under 1 ns and times that do not grow with
  the input size (`Comparison.warnings`, `showWarnings:`).
- `verify:` on `compare`, `matrix`, `runComparison`, `measureAll` and
  `measureDiff` checks that rows return equal results (`deepEquals`),
  throwing `OutputMismatchError`.
- `JsonTableRenderer`, `Comparison.fromJson`, `parseComparisons`,
  `Metric.byName`, and `BenchmarkDiff` with `ChangeKind` for regression
  checks.
- Tables record their `environment` (`detectRuntime()`,
  `currentEnvironment()`).
- `dart run microbench run` compiles and runs benchmarks on `jit`, `aot`,
  `js` and `wasm` (`runBenchmarks`, `planRun`, `findBenchmarks`), and
  `dart run microbench diff` compares saved results.
- Guides: getting trustworthy numbers, and migrating from
  `benchmark_harness`.
- Bars no longer fail when a run is faster than the clock resolution, and
  infinite values format as `Infinity`.

# 0.1.0

- Initial release, extracted from the benchmark harness shared by
  [hashlib](https://pub.dev/packages/hashlib),
  [cipherlib](https://pub.dev/packages/cipherlib) and
  [convertlib](https://pub.dev/packages/convertlib).
- `SyncBenchmark`, `AsyncBenchmark` and `SkippedBenchmark`, with
  `SyncBenchmark.from` and `AsyncBenchmark.from` for closures.
- `BenchmarkOptions` for warmup, duration and batch sizing.
- `Measurement` with median, best, worst and median absolute deviation, and
  JSON support.
- `Metric.throughput`, `Metric.rate`, `Metric.runtime` and
  `Metric.perSecond`.
- `runComparison` and `Comparison`, rendered by `MarkdownTableRenderer`,
  `HtmlTableRenderer` and `TextTableRenderer`, or serialized with `toJson`.
- `package:microbench/io.dart`: `ReportFile`, `embedFile`, `compileAndRun`
  and `environmentSummary`.
- Executables `microbench:embed` and `microbench:exe`.
