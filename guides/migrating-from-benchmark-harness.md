# Migrating from benchmark_harness

Port one benchmark first. Keep the input, setup, and timed operation the
same, then establish a fresh baseline with microbench before moving the
rest of the suite.

## Class by class

| benchmark_harness                    | microbench                                                            |
| ------------------------------------ | --------------------------------------------------------------------- |
| `class X extends BenchmarkBase`      | `class X extends SyncBenchmark`                                       |
| `class X extends AsyncBenchmarkBase` | `class X extends AsyncBenchmark`                                      |
| `X() : super('name')`                | `X() : super('name')`, or `super('name', bytesPerRun)` for throughput |
| `void run()`                         | `Object? run()`: **return the result**                                |
| `void setup()` / `void teardown()`   | the same, still untimed                                               |
| `X().report()`                       | `await X().measureRate()`, or a `group` of several with `measureDiff` |
| `X().measure()` (microseconds)       | `(await X().measure()).runtimeMicros`                                 |
| `ScoreEmitter`                       | a `TableRenderer`, or `log:` on `measureRate`                         |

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

Future<void> main() => SortBenchmark().measureRate(metric: Metric.runtime);
```

Returning the result matters: microbench keeps it alive, so the compiler
cannot decide the work is unused and remove it.

## Or drop the class

Most benchmarks need no class at all. Declare them like tests:

```dart
import 'package:microbench/microbench.dart';

void main() {
  final data = List.generate(1000, (i) => (i * 7919) % 1000);

  group('sort 1000 ints', () {
    benchmark('List.sort', () => List.of(data)..sort());
    benchmark('sorted copy', () => ([...data]..sort()));
  });
}
```

`setup` and `teardown` become named arguments of `benchmark`. Or measure a
map of closures right away with `compare`:

```dart
await compare('sort 1000 ints', {
  'List.sort': () => List.of(data)..sort(),
  'sorted copy': () => ([...data]..sort()),
});
```

## Numbers will differ

Do not compare old and new numbers directly:

- benchmark_harness times `exercise()`, which by default calls `run()` ten
  times. microbench reports the time of **one** `run()`.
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

- Several implementations in one table, compared with a baseline row and
  marked 〰️ (`≈ same` in text) when the difference is noise.
- `--verify`, to check that every implementation returns the same result.
- `--save` and `--baseline`, to fail CI on a regression.
- `dart run microbench --target=jit,aot,js,wasm`, to run on every
  runtime.
- Run the file with `dart run microbench` (a native AOT executable, the
  default, like release and profile builds) rather than `dart run
  file.dart` (the JIT, like debug builds), unless the JIT is where your
  code runs.

[All guides](README.md) · Next: [How microbench measures](how-it-works.md)
