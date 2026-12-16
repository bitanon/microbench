# How microbench compares

Three packages on pub.dev measure Dart code: microbench,
[benchmark_harness](https://pub.dev/packages/benchmark_harness) and
[bench_press](https://pub.dev/packages/bench_press). This page sets out what
each one does, so you can pick the one that fits.

The facts are as of 14 December 2026, for microbench 0.10.0,
benchmark_harness 2.4.0 and bench_press 0.4.2. They come from each
package's pub.dev page and API, its `pubspec.yaml`, its README and its
source; the [sources](#sources) are listed at the end. Packages change, so
check their pages for the current state.

## At a glance

|                          | microbench 0.10.0                                  | benchmark_harness 2.4.0                        | bench_press 0.4.2                                                        |
| ------------------------ | -------------------------------------------------- | ---------------------------------------------- | ------------------------------------------------------------------------ |
| Publisher                | bitanon.dev                                        | tools.dart.dev, the Dart team                  | kevmoo.com                                                               |
| Released                 | December 2026                                      | 25 November 2025                               | 25 October 2026                                                          |
| Dart SDK                 | 3.0 or later                                       | 3.10 or later                                  | 3.13 or later                                                            |
| Dependencies             | none                                               | 1: `args`                                      | 7: `args`, `io`, `meta`, `path`, `source_span`, `stack_trace`, `yaml`    |
| Library on the web       | yes                                                | yes                                            | no: pub.dev lists native platforms only                                  |
| Runner targets           | JIT, AOT, JS, Wasm                                 | JIT, AOT, JS, Wasm (`bench --flavor`)          | JIT, AOT, JS, Wasm                                                       |
| Declaring benchmarks     | `suite` and `benchmark` functions, or classes      | classes: `BenchmarkBase`, `AsyncBenchmarkBase` | classes: `Benchmark`, `AsyncBenchmark`; `Benchmark.compare` and `matrix` |
| Result of a benchmark    | trimmed mean per run, with a 95% margin (`--full`) | average time of one `exercise()`               | median per operation, its spread (MAD), and ratio intervals              |
| Side-by-side table       | yes, with ratios to the best or a baseline         | no: one line per benchmark                     | yes, in Markdown                                                         |
| Output formats           | text, Markdown, HTML, JSON, CSV, Go `testing`      | a line: `Name(RunTime): 12.3 us.`              | console, Markdown, JSON                                                  |
| Compare with a saved run | `--baseline`, `microbench diff`                    | no                                             | `--diff` with a file or a Git ref, `bench_press diff`                    |
| Several processes        | `--processes=N`, pooled                            | no                                             | runs each target in its own process or isolate                           |

benchmark_harness is the most used: about 124,000 downloads in the 30 days
before this date, and 246 packages depend on it. bench_press had about 700
downloads in the same period.

## benchmark_harness

The Dart project's own harness. A benchmark extends `BenchmarkBase`,
overrides `run`, and calls `report()`, which prints one line such as
`Template(RunTime): 12.3 us.`. The number is the average time of one
`exercise()`, which calls `run` 10 times by default, over at least 2
seconds. There is no spread, no comparison between benchmarks and no saved
results. The `bench` command compiles one file for AOT, JIT, JS or Wasm and
runs it, and `PerfBenchmarkBase` can attach Linux `perf` to the measured
part.

Pick it when you want the Dart project's format and nothing else, or when
other tools already read its `RunTime` lines.

## bench_press

A statistics-first framework. A benchmark extends `Benchmark`, and
`Benchmark.compare` runs a baseline against candidates. Results give the
median time per operation, the median absolute deviation, a robust
coefficient of variation, and confidence intervals for ratios by Fieller's
method. Its command line runs, validates and reports benchmarks, compares
runs with `diff` or `--diff`, which also reads a results file as it was
committed at a Git ref, and can pin processes to CPUs with Linux `taskset`.
`--fail-on-unstable` fails a run when a benchmark's warmup did not reach a
steady state.

Pick it when you want its ratio intervals or Git-ref baselines, and you can
require Dart 3.13 and seven dependencies in native code.

## microbench

A harness for tables of variants. Benchmarks are declared with `suite` and
`benchmark`, like tests, or as classes, and each table compares its rows
with the best: `57.8 kops/s (11.84x slower)`, or in Markdown with a
baseline row. With `--full`, each cell is
measured in 3 processes and pooled, and shows a 95% confidence margin.
`--baseline` and `microbench diff` flag a change only when it passes the
threshold and, given enough samples, a rank test on them. Tables write text, Markdown, HTML,
JSON, CSV, or the format of Go's `testing` package that `benchstat` reads,
and `microbench report` writes a saved run again in any of them.

It has no dependencies, supports Dart 3.0 and later, and its library runs on
every platform, the web included. Code written for benchmark_harness runs
on it by changing one import
([Migrating from benchmark_harness](migrating-from-benchmark-harness.md)).

Pick it when you compare several implementations side by side, publish the
tables, or check for regressions in CI.

## Sources

Read on 14 December 2026.

- benchmark_harness: [pub.dev page](https://pub.dev/packages/benchmark_harness),
  [score API](https://pub.dev/api/packages/benchmark_harness/score)
  (downloads, platforms),
  [package API](https://pub.dev/api/packages/benchmark_harness) (version,
  date, SDK, dependencies),
  [dependents](https://pub.dev/packages?q=dependency%3Abenchmark_harness),
  and the 2.4.0 source (`lib/src/benchmark_base.dart`,
  `lib/perf_benchmark_harness.dart`, `bin/bench.dart`).
- bench_press: [pub.dev page](https://pub.dev/packages/bench_press),
  [score API](https://pub.dev/api/packages/bench_press/score),
  [package API](https://pub.dev/api/packages/bench_press), and the 0.4.2
  source (`lib/src/stats/metrics.dart`, `lib/src/stats/fieller.dart`,
  `lib/src/cli/run_command.dart`, `lib/src/cli/cpu_affinity.dart`,
  `lib/src/telemetry/git_diff.dart`).
- microbench: this repository at 0.10.0.
