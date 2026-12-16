# Migrating from benchmark_harness

Move in two steps. First swap one import: your benchmarks run as they are,
measured by microbench. Then port them one at a time to microbench's own
API, which adds tables, saved runs and regression checks.

## Step 1: swap the import

Replace the dev dependency, then the import in each benchmark file:

```sh
dart pub remove benchmark_harness
dart pub add dev:microbench
```

```dart
// Before:
import 'package:benchmark_harness/benchmark_harness.dart';
// After:
import 'package:microbench/harness.dart';
```

`BenchmarkBase`, `AsyncBenchmarkBase`, `ScoreEmitter`, `PrintEmitter`,
`ScoreEmitterV2` and `PrintEmitterV2` keep their names and members, so the
code compiles unchanged, and `report()` still prints one line per
benchmark:

```text
Template(RunTime): 0.0123 us.
```

The score is still the time of one `exercise()` in microseconds, and
`exercise()` still calls `run()` 10 times unless you override it (once for
`AsyncBenchmarkBase`). What changes:

- **How it measures.** benchmark_harness reports one mean over 2 seconds.
  microbench warms up until the time stops improving, then times 40
  batches and reports their mean without the slowest 10% (see
  [How microbench measures](how-it-works.md)).
- **`warmup()` is not called.** The warmup runs `exercise()`. Work that
  must happen before measuring belongs in `setup()`.
- **`measureFor(f, minimumMillis)` ignores `minimumMillis`.** The
  program's options set how long it measures, as for `measure()`.
- **Options.** `--quick`, `--full`, `--samples`, `--warmup` and
  `--statistic` apply, through `dart run microbench --quick` or
  `MICROBENCH_ARGS="--quick" dart run file.dart`. Nothing else does: there
  are no tables, `--save`, `--baseline` or `--processes` until step 2.
- `PerfBenchmarkBase`, from `perf_benchmark_harness.dart`, has no
  counterpart.

`dart run microbench` finds `*_benchmark.dart` files under `benchmark/` and
compiles them ahead of time, as release builds are. `dart run file.dart`
still works, on the JIT, as debug builds run.

## Step 2: microbench's own API

Port one benchmark first. Keep the input, setup, and timed operation the
same, then establish a fresh baseline with microbench before moving the
rest of the suite.

### Class by class

| benchmark_harness                    | microbench                                                            |
| ------------------------------------ | --------------------------------------------------------------------- |
| `class X extends BenchmarkBase`      | `class X extends SyncBenchmark`                                       |
| `class X extends AsyncBenchmarkBase` | `class X extends AsyncBenchmark`                                      |
| `X() : super('name')`                | `X() : super('name')`, or `super('name', bytesPerRun)` for throughput |
| `void run()`                         | `Object? run()`: **return the result**                                |
| `void setup()` / `void teardown()`   | the same, still untimed                                               |
| `X().report()`                       | `await X().report()`, or a `suite` of several with `compareWith`      |
| `X().measure()` (microseconds)       | `(await X().measure()).runtimeMicros`                                 |
| `ScoreEmitter`                       | a `Renderer`, or `log:` on `report`                                   |

Before:

```dart
import 'package:benchmark_harness/benchmark_harness.dart';

class SortBenchmark extends BenchmarkBase {
  SortBenchmark() : super('sort');

  late List<int> data;

  @override
  void setup() => data = List.generate(1000, (i) => (i * 7919) % 1000);

  @override
  void run() => List.of(data)..sort();
}

void main() => SortBenchmark().report();
```

After:

```dart
import 'package:microbench/microbench.dart';

class SortBenchmark extends SyncBenchmark {
  SortBenchmark() : super('sort');

  late List<int> data;

  @override
  void setup() => data = List.generate(1000, (i) => (i * 7919) % 1000);

  @override
  Object? run() => List.of(data)..sort();
}

Future<void> main() => SortBenchmark().report(metric: Metric.runtime);
```

Returning the result matters: microbench keeps it alive, so the compiler
cannot decide the work is unused and remove it.

### Or drop the class

Most benchmarks need no class at all. Declare them like tests:

```dart
import 'package:microbench/microbench.dart';

void main() {
  final data = List.generate(1000, (i) => (i * 7919) % 1000);

  suite('sort 1000 ints', () {
    benchmark('List.sort', () => List.of(data)..sort());
    benchmark('sorted copy', () => ([...data]..sort()));
  });
}
```

`setup` and `teardown` become named arguments of `benchmark`.

## Numbers will differ

Do not compare old and new numbers directly:

- benchmark_harness, and the drop-in of step 1, time `exercise()`, which by
  default calls `run()` ten times. `SyncBenchmark` and `benchmark` report
  the time of **one** `run()`.
- microbench reports the mean of many samples **without the slowest
  10%**, not a mean over the whole timing window, so a few slow outliers
  move it less.
- benchmark_harness measures each benchmark alone after a fixed warmup; on
  the JIT, the order benchmarks run in can then shift results by tens of
  percent. microbench warms every benchmark of a comparison through one
  shared loop and measures them in turns (see
  [How microbench measures](how-it-works.md)).

Measure the old and new code again with microbench, side by side, instead.

## What you get on top

- Several implementations in one table, each shown as so many times
  slower than the best, or in Markdown faster or slower than a baseline
  row.
- `--verify`, to check that every implementation returns the same result.
- `--save` and `--baseline`, to fail CI on a regression.
- `dart run microbench --target=jit,aot,js,wasm`, to run on every
  runtime.
- Run the file with `dart run microbench` (a native AOT executable, the
  default, like release and profile builds) rather than `dart run
  file.dart` (the JIT, like debug builds), unless the JIT is where your
  code runs.

[All guides](README.md) · Next: [How microbench measures](how-it-works.md)
