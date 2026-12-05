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

  group('Sort 10000 ints', () {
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
  see it is unused, so the work cannot be optimized away.
- **Keep each variant doing the same job.** `--verify` checks that the
  variants of a group return equal results before anything is timed; use
  it every time you change a benchmark.

## Setup and teardown

For a resource that should live across all runs, such as a file, a socket
or a large structure that runs only read, use `setup` and `teardown`. They
run once per benchmark, untimed, even if a run throws:

```dart
late RandomAccessFile file;

benchmark(
  'read 4 KB',
  () => (file..setPositionSync(0)).readSync(4096),
  setup: () => file = File('data.bin').openSync(),
  teardown: () => file.closeSync(),
);
```

## Report throughput with `size`

`size` is the amount of work in one run. When every benchmark of a group
sets it, the table shows throughput instead of runs per second:

```dart
final bytes = Uint8List(1 << 20);

group('Encode 1 MB', () {
  benchmark('base64', () => base64.encode(bytes), size: bytes.length);
});
```

With bytes, the cells read in bits per second (`4.2 Gbps`). For another
unit, call `compare`, `matrix` or `runComparison` with
`metric: Metric.perSecond('items')`.

## One row over several inputs

Rankings often change with input size. Give each run a `column`, and
declare one run per column in a loop; rows are matched by name:

```dart
group('Sum a list', () {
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
Sum a list  16 items                     1024 items
  for loop  68.95M ops/s [best]          1.37M ops/s [best]
  fold      20.84M ops/s (3.31x slower)  377.37K ops/s (3.63x slower)
```

A row that has no run for a column leaves that cell empty. Groups that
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

## Use the result in code: `compare` and `matrix`

`benchmark` declarations run after `main` returns. When the program needs
the numbers, `compare` measures a map of closures right away and returns
the table:

```dart
final table = await compare('Join', {
  'join': () => words.join(),
  'StringBuffer': () => (StringBuffer()..writeAll(words)).toString(),
}, verify: true);

final group = table.groups.single;
final fastest = [
  for (var r = 0; r < group.rows.length; r++)
    if (table.cell(group, r, 0).isBest) group.rows[r].name,
];
```

`matrix` does the same over a list of inputs, one column each:

```dart
await matrix<List<int>>(
  'Copy bytes',
  cases: [List.filled(1024, 0), List.filled(1 << 20, 0)],
  size: (bytes) => bytes.length, // throughput; columns labeled 1KB, 1MB
  variants: {
    'List.of': (bytes) => List.of(bytes),
    'toList': (bytes) => bytes.toList(),
  },
);
```

## Reusable benchmarks: classes

To share a benchmark between files, or to keep a familiar
`benchmark_harness` shape, extend `SyncBenchmark` or `AsyncBenchmark`:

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
  await JsonDecode(text).measureRate();
  // Several against the first, in the terminal:
  await JsonDecode(text).measureDiff([OtherDecode(text)], verify: true);
  // Or every statistic:
  final m = await JsonDecode(text).measure();
  print('${m.runtimeMicros} us per run, ${m.samples} samples');
}
```

`runComparison` puts classes into a table with several groups and columns;
see [Custom tables and reports](custom-reports.md).

## Compare with another package

Put both in one group, yours first so the others are compared with it, and
add the other package as a dev dependency (`dart pub add dev:name`):

```dart
group('Base64 encode 1 KB', () {
  benchmark('mine', () => myEncode(bytes), size: bytes.length);
  benchmark('dart:convert', () => base64.encode(bytes), size: bytes.length);
});
```

## Choosing an API

| You want to                                        | Use                                              |
| -------------------------------------------------- | ------------------------------------------------ |
| compare a few implementations                      | `group` and `benchmark`                          |
| see how they scale with input                      | `benchmark(..., column:)` in a loop, or `matrix` |
| use the numbers in code                            | `compare` or `matrix`                            |
| reuse benchmarks, or port `benchmark_harness` code | `SyncBenchmark` / `AsyncBenchmark`               |
| build a report with several tables                 | `runComparison` ([guide](custom-reports.md))     |

[All guides](README.md) · Next: [Running benchmarks](running-benchmarks.md)
