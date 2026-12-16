# Writing good benchmarks

A benchmark answers one question: how long does _this operation_ take? The
harness handles timing; this guide is about deciding what the operation is,
and choosing the API that expresses it best.

## Decide what one run does

Everything inside the function you pass to `benchmark` is timed, on every
run. Everything outside it is not.

```dart
void main() {
  final data = List.generate(10000, (i) => (i * 7919) % 10000); // untimed

  suite('Sort 10000 ints', () {
    benchmark('List.sort', () => List.of(data)..sort()); // timed: copy + sort
  });
}
```

- **Build inputs once, outside.** Reading input that was built in advance
  is cheap; building it on every run would be measured too.
- **Copy what the operation mutates.** Sorting `data` itself would make
  every later run sort an already-sorted list. Here the copy is part of
  each run, so give every variant the same copy, and compare like with
  like.
- **Return the result.** The harness stores it where the compiler cannot
  see it is unused, so the work cannot be optimized away. When the work
  makes many values rather than one, such as a loop over a list, pass each
  to `consume`, which stores it the same way. Each call costs a store, and
  a `double` is boxed first.
- **Keep each variant doing the same job.** `--verify` checks that the
  variants of a suite return equal results before anything is timed; use
  it every time you change a benchmark.

## Setup and teardown

For a resource that should live across all runs, such as a file, a socket
or a large structure that runs only read, use `setup` and `teardown`. They
run once per benchmark, untimed, even if a run throws:

```dart
late RandomAccessFile file;

benchmark(
  'read 4 KiB',
  () => (file..setPositionSync(0)).readSync(4096),
  setup: () => file = File('data.bin').openSync(),
  teardown: () => file.closeSync(),
);
```

### Hooks for a whole suite

When the benchmarks of a suite share their setup, declare it once, as with
`package:test`'s hooks. `setup` and `teardown` run around each benchmark of
the enclosing suite and the suites inside it; `setupAll` runs once before
the suite's first benchmark, and `teardownAll` once after its last. Outside
any suite, they apply to every benchmark of the program. They are untimed
and may be `async`:

```dart
suite('Iterate 100k items', () {
  List<int>? list;
  setupAll(() => list = List.generate(100000, (i) => i));
  teardownAll(() => list = null);
  benchmark('forEach', () => list!.forEach(consume));
  benchmark('for-in', () {
    for (final i in list!) {
      consume(i);
    }
    return null;
  });
});
```

- **Order.** The hooks of outer suites run first, then those of inner
  ones, then the benchmark's own `setup`; teardowns run in reverse.
- **When.** The benchmarks of one column are all set up before any is
  measured, and torn down after all are, so a hook runs once per benchmark
  and column, never between runs.
- **Left out.** When `--filter` or `--update` measures none of a suite's
  benchmarks, its `setupAll` does not run. When it measures only some,
  `teardownAll` runs at the end of the run.
- **Scope.** Hooks apply to `benchmark` declarations, not to classes passed
  to `compareTable`.

## Report throughput with `size`

`size` is the amount of work in one run. When every benchmark of a suite
sets it, the table shows throughput instead of runs per second:

```dart
final bytes = Uint8List(1 << 20);

suite('Encode 1 MB', () {
  benchmark('base64', () => base64.encode(bytes), size: bytes.length);
});
```

With bytes, the cells read in bytes per second (`525 MB/s`; see
[Units](reading-results.md#units)). For another unit, call `compareTable`
with `metric: Metric.perSecond('items')`, or `Metric.timePer('item')` for
the time of one item.

## One row over several inputs

Rankings often change with input size. Give each run a `column`, and
declare one run per column in a loop; rows are matched by name:

```dart
suite('Sum a list', () {
  for (final n in [16, 1024]) {
    final list = List.generate(n, (i) => i);
    benchmark('for loop', column: '$n items', () {
      var sum = 0;
      for (var i = 0; i < list.length; i++) {
        sum += list[i];
      }
      return sum;
    });
    benchmark('fold', column: '$n items', () {
      return list.fold<int>(0, (a, b) => a + b);
    });
  }
});
```

```text
Sum a list  16 items                    1024 items
  for loop  69 Mops/s [best]            1.37 Mops/s [best]
  fold      20.8 Mops/s (3.31x slower)  377 kops/s (3.63x slower)
```

A row that has no run for a column leaves that cell empty. Suites that
share a metric and columns share a table; others get their own.

## Async code

A run that returns a `Future` is awaited before the next one starts. Either
return the `Future` directly:

```dart
benchmark('load', () => Future.microtask(() => List.filled(1024, 1)));
```

or write the run as an `async` function and `await` inside it as usual:

```dart
benchmark('load and sum', () async {
  final data = await Future.microtask(() => List.filled(1024, 1));
  return data.fold<int>(0, (a, b) => a + b);
});
```

Setup and teardown can be `async` too. The `async` keyword costs a little
per run, so write the variants you compare the same way.

## Use the result in code: `compareTable`

`benchmark` declarations run after `main` returns. When the program needs
the numbers, `compareTable` measures right away and returns the table:

```dart
final table = await compareTable(
  columns: ['Rate'],
  metric: Metric.rate,
  verify: true,
  suites: {
    'Join': (_) => [
          SyncBenchmark.from('join', () => words.join()),
          SyncBenchmark.from(
              'StringBuffer', () => (StringBuffer()..writeAll(words)).toString()),
        ],
  },
);

final suite = table.suites.single;
final fastest = [
  for (var r = 0; r < suite.rows.length; r++)
    if (table.cell(suite, r, 0).isBest) suite.rows[r].name,
];
```

Give it several `columns` to measure each row over several inputs: the
builder gets the column's index.

## Reusable benchmarks: classes

To share a benchmark between files, or to keep a familiar
`benchmark_harness` shape, extend `SyncBenchmark` or `AsyncBenchmark`. (To
run `benchmark_harness` code unchanged, import
`package:microbench/harness.dart` instead; see
[Migrating from benchmark_harness](migrating-from-benchmark-harness.md).)

```dart
class JsonDecode extends SyncBenchmark {
  JsonDecode(this.text) : super('jsonDecode', text.length); // name, size

  final String text;

  @override
  Object? run() => jsonDecode(text);
}

Future<void> main() async {
  final text = jsonEncode(List.generate(100, (i) => {'id': i}));
  // One line, like benchmark_harness's report():
  await JsonDecode(text).report();
  // Several against the first, in the terminal:
  await JsonDecode(text).compareWith([OtherDecode(text)], verify: true);
  // Or every statistic:
  final m = await JsonDecode(text).measure();
  print('${m.runtimeMicros} us per run, ${m.samples} samples');
}
```

`compareTable` puts classes into a table with several suites and columns;
see [Custom tables and reports](custom-reports.md).

## Compare with another package

Put both in one suite, yours first so Markdown and HTML reports compare the
others with it, and add the other package as a dev dependency
(`dart pub add dev:name`):

```dart
suite('Base64 encode 1 KiB', () {
  benchmark('mine', () => myEncode(bytes), size: bytes.length);
  benchmark('dart:convert', () => base64.encode(bytes), size: bytes.length);
});
```

## Choosing an API

| You want to                                        | Use                                         |
| -------------------------------------------------- | ------------------------------------------- |
| compare a few implementations                      | `suite` and `benchmark`                     |
| see how they scale with input                      | `benchmark(..., column:)` in a loop         |
| use the numbers in code                            | `compareTable`                              |
| reuse benchmarks, or port `benchmark_harness` code | `SyncBenchmark` / `AsyncBenchmark`          |
| run `benchmark_harness` code unchanged             | `package:microbench/harness.dart`           |
| build a report with several tables                 | `compareTable` ([guide](custom-reports.md)) |

[All guides](README.md) · Next: [Running benchmarks](running-benchmarks.md)
