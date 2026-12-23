<h1 align="center">
  <img src="https://raw.githubusercontent.com/bitanon/microbench/main/brand/icon.png" width="128" alt="The microbench logo: a cyan micro sign holding an amber dot"><br>
  microbench
</h1>

<p align="center">
  <b>A zero-dependency microbenchmark harness for Dart.</b>
</p>

<p align="center">
  Side-by-side tables &middot; Significance tests &middot; Regression checks &middot; JIT / AOT / JS / WASM &middot; Markdown &middot; HTML &middot; Text &middot; JSON
</p>

<p align="center">
  <a href="https://pub.dev/packages/microbench"><img src="https://img.shields.io/pub/v/microbench?label=pub" alt="package version"></a>
  <a href="https://dart.dev/resources/whats-new#dart-3-0"><img src="https://img.shields.io/badge/dart-%3E%3D%203.0.0-0175C2?logo=dart&amp;logoColor=white" alt="dart support"></a>
  <a href="https://pub.dev/packages/microbench/score"><img src="https://img.shields.io/pub/likes/microbench?logo=dart" alt="likes"></a>
  <a href="https://pub.dev/packages/microbench/score"><img src="https://img.shields.io/pub/points/microbench?logo=dart&amp;color=teal" alt="pub points"></a>
  <a href="https://codecov.io/gh/bitanon/microbench"><img src="https://codecov.io/gh/bitanon/microbench/graph/badge.svg" alt="codecov"></a>
  <a href="https://github.com/bitanon/microbench/actions/workflows/test.yml"><img src="https://github.com/bitanon/microbench/actions/workflows/test.yml/badge.svg" alt="test"></a>
</p>

<p align="center">
  <b>
    <a href="https://bitanon.dev/microbench/">Website</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/microbench/guides/">Guides</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/microbench/api/">API</a> &nbsp;|&nbsp;
    <a href="https://bitanon.dev/microbench/changelog/">Changelog</a>
  </b>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/bitanon/microbench/main/screenshots/demo.gif" alt="microbench comparing three ways to copy a byte buffer: each warms up, then is timed over alternating rounds, with its time per run, spread and ratio to the baseline updating live, and the table of results at the end" width="1038">
  <br>
  <sub>A complete run at the default length, in real time; only the compile step is cut short.</sub>
</p>

Compare Dart implementations on the same inputs, see how their timings vary,
and check for regressions across revisions. Run benchmarks as native
executables, on the Dart VM, or as JavaScript and WebAssembly on Node.js.

- **Fair comparisons.** Variants warm up in turns and are timed in
  alternating rounds through one shared timing loop.
- **Honest numbers.** `--full` gives each time a 95% confidence margin,
  and a table warns when the machine was too busy to trust.
- **Regression checks.** Save a run, compare the next one with it, and fail
  CI on a significant slowdown.
- **Every runtime.** The same file runs AOT, JIT, as JavaScript, or as
  WebAssembly.
- **Any output.** Text, Markdown, HTML, JSON, or a renderer of your own.
- **Zero dependencies.** Add it as a dev dependency; it pulls in nothing
  else.

## 📦 Install

Add `microbench` as a development dependency.

```sh
dart pub add dev:microbench
```

`dart run microbench init` writes a first benchmark to start from,
`benchmark/example_benchmark.dart`, and prints the commands to run next.

To use the runner in any project without typing `dart run`, activate it
once:

```sh
dart pub global activate microbench
```

`microbench` then works like `dart run microbench`. Programs measure with
the microbench their project depends on, so the global runner refuses a
project that uses another major or minor version, and says to run that
project's own `dart run microbench`.

Upgrading from 0.9? [Migrating to 0.10][migrating-to-0.10] maps
every renamed and removed name.

Benchmarks written for `benchmark_harness` run unchanged once their import
is `package:microbench/harness.dart`. See
[Migrating from benchmark_harness][migrating-from-benchmark-harness].

## ⚡ Quickstart

Save this comparison as `benchmark/string_benchmark.dart`. Each variant
returns the string it builds so the harness can consume the result.

```dart
import 'package:microbench/microbench.dart';

void main() {
  suite('Repeat one char, 1000 times', () {
    benchmark('+ operator', () {
      var s = '';
      for (var i = 0; i < 1000; i++) {
        s += 'x';
      }
      return s;
    });
    benchmark('StringBuffer', () {
      final sb = StringBuffer();
      for (var i = 0; i < 1000; i++) {
        sb.write('x');
      }
      return sb.toString();
    });
    benchmark('* operator', () => 'x' * 1000);
  });
}
```

Run a quick comparison from the project root.

```sh
dart run microbench --quick
```

The runner discovers `*_benchmark.dart` files under `benchmark/` and compiles
them to native executables. To run just this file, add
`benchmark/string_benchmark.dart` to the command.

`[best]` marks the fastest variant, and the others show how many times
slower they ran than it, here on one machine.

```text
Repeat one char, 1000 times  Rate
  + operator                 8.57 kops/s (79.82x slower)
  StringBuffer               57.8 kops/s (11.84x slower)
  * operator                 684 kops/s [best]
```

`benchmark` also takes `size` (units processed per run, to show
throughput), `column` (to compare the same rows over several inputs), and
`setup` and `teardown` callbacks that run outside the timed part. Nested
suites join their names. Inside a suite, `setupAll`, `setup`, `teardown`
and `teardownAll` run untimed around its benchmarks, like `package:test`'s
hooks, and `consume(value)` keeps a result that the run cannot return.

For a walkthrough of setup, timing, and the output, see
[Your first benchmark][getting-started].

## 🧭 Choosing a benchmark API

| Use case                                                     | API                                 | Runnable example                   |
| ------------------------------------------------------------ | ----------------------------------- | ---------------------------------- |
| Declare named benchmarks with shared inputs or untimed setup | `suite` and `benchmark`             | [Benchmark suite][suite-example]   |
| Compare rows over several inputs                             | `benchmark(..., column:)`           | [Benchmark suite][suite-example]   |
| Reuse a benchmark with its own setup and teardown            | `SyncBenchmark` or `AsyncBenchmark` | [Benchmark classes][class-example] |
| Build a table with several suites or skipped cells           | `compareTable`                      | [Comparison tables][table-example] |

One import, `package:microbench/microbench.dart`, has all of it and runs on
every platform. `package:microbench/io.dart` adds report-file helpers for
native runtimes.

Use `Metric.runtime` for time per operation or `Metric.rate` for operations
per second. For throughput, supply the number of bytes processed per run:
cells read in bytes per second with decimal prefixes (`852 MB/s`), or in
`MiB/s` or `Gbit/s` with `--units`. For another unit, pair the amount of
work with a metric such as `Metric.perSecond('items')` or
`Metric.timePer('item')`.

## 🖥️ Command-line options

Pass options directly to the runner. For example, this verifies the variants
in matching suites and writes a Markdown report from one benchmark file.

```sh
dart run microbench --quick --verify --out=BENCHMARK.md benchmark/string_benchmark.dart
```

| Option                         | Effect                                                                           |
| ------------------------------ | -------------------------------------------------------------------------------- |
| `-q, --quick` / `--full`       | short trial runs / long runs for close calls                                     |
| `-p, --processes=N`            | pool N processes (default 3 with `--full`, else 1)                               |
| `--samples=N`                  | timed batches per benchmark, over all processes                                  |
| `--warmup=MS`                  | the least warmup per benchmark, in milliseconds                                  |
| `--statistic=NAME`             | `trimmed-mean` (default) or another summary, see the guide                       |
| `-f, --filter=REGEX`           | only rows whose `title / suite / row` matches, ignoring case                     |
| `-l, --list`                   | print the `title / suite / row` of each row `--filter` matches; measure none     |
| `--verify`                     | fail if the rows of a suite return different results                             |
| `-b, --baseline=FILE`          | compare with this program's tables in FILE; exit code 1 on a regression          |
| `--threshold=PCT`              | smallest change `--baseline` reports (default 5)                                 |
| `--fail-on-warning`            | exit code 1 when a table has a warning, such as a busy machine                   |
| `-s, --save=FILE`              | save every result as JSON lines                                                  |
| `--update=FILE`                | measure again only some suites of a saved run; report and save them all          |
| `--force`                      | let `--update` use a file saved in another environment                           |
| `-o, --out=FILE`               | also write the tables to FILE, in the format its extension names; repeatable     |
| `--format=FORMAT`              | `text`, `rich`, `md`, `html`, `json`, `csv`, `gobench`, or a name you registered |
| `--units=UNITS`                | byte rates in `si` (`MB/s`, default), `iec` (`MiB/s`) or `bits` (`Mbit/s`)       |
| `--time-unit=UNIT`             | times in `auto` (default), `ns`, `us`, `ms` or `s`                               |
| `--progress=MODE`              | progress on standard error: `auto`, `rich`, `plain`, `off`                       |
| `-t, --target=LIST`            | runner only: `jit`, `aot`, `js`, `wasm` or `all` (default `aot`)                 |
| `--out-dir=DIR`                | runner only: where compiled files go (default `build/microbench`)                |
| `-h, --help` / `-V, --version` | the help / the version                                                           |

A value follows `=` or a space, so `-p3`, `-p 3`, `--processes 3` and
`--processes=3` are the same, and short flags combine, as in `-qp3`.

A plain `main()` receives options from the runner, whether it declares
benchmarks or calls `compareTable` directly. When invoking
a file directly with `dart run <file>`, wrap the body in
`microbench(args, body)` to read its command-line arguments. The runner also
accepts custom program arguments after `--`. `dart run microbench help`
lists everything.

In a terminal, a live panel on standard error shows each variant warming
up, its time per run, spread and ratio as samples arrive, and the time
left. Logs and CI get a plain line per finished cell instead (`--progress=`).
The tables, too, show in a box with colors on a terminal, and as plain text
in a file, a pipe or CI (`--format=rich` or `text` picks one).
[Running benchmarks][running-benchmarks]

## 🎯 Trusting the numbers

The variants of a suite are measured together:

- **Warmup in turns.** Each variant warms up until it stops getting faster.
- **Alternating rounds.** Batches of about 50 ms are timed over rounds that
  alternate the variants' order, so gradual changes in machine load affect
  them all alike.
- **One timing loop.** Every variant goes through the same loop, and its
  results are kept where the compiler cannot discard them.
- **A robust summary.** Each cell reports the mean of its batch times
  without the slowest 10%: close to what a program pays over many calls,
  with the garbage collection the code causes counted and the worst spikes
  from the rest of the machine left out. `--statistic=` picks another
  summary.
- **Warnings.** A table warns when its samples varied too much to trust.

Use `--quick` while building a benchmark and `--full` for close calls and
published numbers: it repeats the measurement in 3 processes and pools
them, so one lucky or unlucky process cannot decide the result, and shows
each time with its 95% confidence margin, such as `±0.5%`.

`[best]` marks the best measured score in a column. Every other row shows
how many times slower it is than that one, even `1x` when the two are
equal to two decimals. A small ratio can still be noise: compare it with
the margins. Check that both variants do equivalent work with `--verify`,
and repeat close comparisons on representative inputs. When rows appear
in two or more suites, the table ends with a `Geomean` line that marks the
one closest to the best overall and shows how many times slower each other
is, such as `Geomean: crypto 1.75x slower · hashlib [best]`. Markdown and
HTML reports compare each row with a baseline row instead.
[Reading the results][reading-results] ·
[How microbench measures][how-it-works]

## 📉 Catching regressions

Save a baseline on the reference revision. After changing the code, run the
same file on the same machine, SDK, and runtime.

```sh
dart run microbench --save=before.jsonl benchmark/string_benchmark.dart
# On the candidate revision
dart run microbench --baseline=before.jsonl benchmark/string_benchmark.dart
```

The candidate exits with code 1 if the time per run increases by more than
the threshold (5% by default) and the samples show a significant difference.
With too few samples for the test, the threshold alone determines the verdict.
If both runs are already saved, compare them without measuring again.

```sh
dart run microbench diff --threshold=5 before.jsonl after.jsonl
dart run microbench diff --format=md -o diff.md before.jsonl after.jsonl
```

The summary ends with the geometric mean of the changes, such as
`geomean -2.1% over 14 cells`. `--format=md` writes the changes as a table
for a pull request comment, and `--format=json` for other tools.

One file holds every program of a run, and each program compares only
with its own tables; give each runtime its own file. If the two runs used
a different runtime, SDK or operating system, the diff warns that the
times are not comparable.
[Regressions and CI][regressions-and-ci]

## 🌍 Every runtime

The runner defaults to native AOT, because release and profile builds
(Flutter release and profile mode, `dart compile exe`) are compiled ahead
of time; the JIT is what debug builds and `dart run` use. Select one target
or a comma-separated list to measure the same file on several runtimes.

```sh
dart run microbench --target=jit,aot,js,wasm --quick benchmark/string_benchmark.dart
```

The JS and Wasm targets run on Node.js. Wasm requires a Dart SDK with
`dart compile wasm` and Node.js 22 or later. A program on the web cannot
write files, so it prints them, and the runner writes the files `--save`
and `--out` name. Nor can it read them, so the runner compares a web run
with `--baseline` itself; `--update` needs a native runtime. With
`--processes` or `--full`, the runner starts each process of a web program
and pools their samples, since the program cannot start itself.

## 📝 Report files

Use `--out=BENCHMARK.md` or `--out=results.html` to write a formatted table,
ending with the processor count, operating system and Dart version it ran on.
For a report with your own headings, use `ReportFile` and
`describeEnvironment()`. [Report example][report-example] ·
[Custom tables and reports][custom-reports]

To write a saved run again, in another format or other units, without
measuring it again:

```sh
dart run microbench report --units=iec -o BENCHMARK.md all.jsonl
```

The report still names the machine the run was measured on.

For other tools, `--format=csv` writes one line per cell, and
`--format=gobench` the format of Go's `testing` package, which
[benchstat](https://pkg.go.dev/golang.org/x/perf/cmd/benchstat) reads.
[Formats for other tools][formats-for-other-tools]

To refresh part of a saved report, measure only the suites that changed:

```sh
dart run microbench --full --filter=join --update=all.jsonl --out=BENCHMARK.md benchmark/string_benchmark.dart
```

`--update` measures again only the suites `--filter` matches and those the
saved file lacks, keeps the saved cells of every other suite, writes the
whole report, including your program's own headings, and saves the merged
run back to the file.
[Updating part of a report][updating-part-of-a-report]

## 🍳 Examples

The [quickstart example][quickstart-example] runs as written. Explore the
other examples by task.

| Example                                                 | Shows                                                                                           |
| ------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| [suite_example.dart][suite-example]                     | `benchmark()`/`suite()` in a plain `main`: nested suites, hooks, `consume`, throughput, columns |
| [class_example.dart][class-example]                     | `SyncBenchmark`/`AsyncBenchmark` classes, raw `Measurement` statistics, `compareWith`           |
| [table_example.dart][table-example]                     | `compareTable` with suites and columns, skipped cells, a custom `Metric`, every renderer        |
| [custom_renderer_example.dart][custom-renderer-example] | a `Renderer` of your own (TSV)                                                                  |
| [settings_example.dart][settings-example]               | `RunSettings` to configure a block from code and collect its tables                             |
| [regression_example.dart][regression-example]           | saving results as JSON and `BenchmarkDiff` against them                                         |
| [report_example.dart][report-example]                   | `ReportFile` and `describeEnvironment` (VM only)                                                |

## 📚 Guides

Start with the first two, then pick the task at hand. The
[guide index][guide-index] says what each one covers.

| Section     | Guides                                                                                                                                                                                                                                                                                                                                       |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Get started | [Your first benchmark][getting-started] · [Reading the results][reading-results]                                                                                                                                                                                                                                                             |
| How-to      | [Writing good benchmarks][writing-benchmarks] · [Running benchmarks][running-benchmarks] · [Regressions and CI][regressions-and-ci] · [Custom tables and reports][custom-reports] · [Benchmarking in a Flutter app][flutter] · [Migrating from benchmark_harness][migrating-from-benchmark-harness] · [Migrating to 0.10][migrating-to-0.10] |
| Concepts    | [How microbench measures][how-it-works] · [How microbench compares][comparison]                                                                                                                                                                                                                                                              |

## 🏗️ Used by

These libraries publish their benchmark tables with microbench:

- [hashlib](https://pub.dev/packages/hashlib): hashes, MACs and password
  KDFs. [Benchmarks](https://github.com/bitanon/hashlib/blob/main/BENCHMARK.md)
- [convertlib](https://pub.dev/packages/convertlib): Base-N, UTF and other
  codecs. [Benchmarks](https://github.com/bitanon/convertlib/blob/main/BENCHMARK.md)
- [cipherlib](https://pub.dev/packages/cipherlib): ciphers, AEAD and
  ML-KEM. [Benchmarks](https://github.com/bitanon/cipherlib/blob/master/BENCHMARK.md)

## 📄 License

BSD 3-Clause License. See the [LICENSE][license] file for details. Issues and
contributions are welcome at
[github.com/bitanon/microbench](https://github.com/bitanon/microbench).

[migrating-to-0.10]: https://github.com/bitanon/microbench/blob/main/guides/migrating-to-0.10.md
[migrating-from-benchmark-harness]: https://github.com/bitanon/microbench/blob/main/guides/migrating-from-benchmark-harness.md
[getting-started]: https://github.com/bitanon/microbench/blob/main/guides/getting-started.md
[suite-example]: https://github.com/bitanon/microbench/blob/main/example/suite_example.dart
[class-example]: https://github.com/bitanon/microbench/blob/main/example/class_example.dart
[table-example]: https://github.com/bitanon/microbench/blob/main/example/table_example.dart
[running-benchmarks]: https://github.com/bitanon/microbench/blob/main/guides/running-benchmarks.md
[reading-results]: https://github.com/bitanon/microbench/blob/main/guides/reading-results.md
[how-it-works]: https://github.com/bitanon/microbench/blob/main/guides/how-it-works.md
[regressions-and-ci]: https://github.com/bitanon/microbench/blob/main/guides/regressions-and-ci.md
[report-example]: https://github.com/bitanon/microbench/blob/main/example/report_example.dart
[custom-reports]: https://github.com/bitanon/microbench/blob/main/guides/custom-reports.md
[formats-for-other-tools]: https://github.com/bitanon/microbench/blob/main/guides/custom-reports.md#formats-for-other-tools
[updating-part-of-a-report]: https://github.com/bitanon/microbench/blob/main/guides/running-benchmarks.md#updating-part-of-a-report
[quickstart-example]: https://github.com/bitanon/microbench/blob/main/example/example.dart
[custom-renderer-example]: https://github.com/bitanon/microbench/blob/main/example/custom_renderer_example.dart
[settings-example]: https://github.com/bitanon/microbench/blob/main/example/settings_example.dart
[regression-example]: https://github.com/bitanon/microbench/blob/main/example/regression_example.dart
[guide-index]: https://github.com/bitanon/microbench/blob/main/guides/README.md
[writing-benchmarks]: https://github.com/bitanon/microbench/blob/main/guides/writing-benchmarks.md
[flutter]: https://github.com/bitanon/microbench/blob/main/guides/flutter.md
[comparison]: https://github.com/bitanon/microbench/blob/main/guides/comparison.md
[license]: https://github.com/bitanon/microbench/blob/main/LICENSE
