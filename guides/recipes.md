# Recipes

Short answers to "how do I...?". Each recipe goes inside the body of
`runSuite` (see [Your first benchmark](getting-started.md)) unless it says
otherwise.

Most recipes use `compare` and `matrix`, which measure right away and fit in
a few lines. Anything `compare` does, a `group` of `benchmark`s does too:
see [the last recipe](#compare-or-benchmark).

## Test with several input sizes

Use `matrix`: every variant runs on every case, with one column per case.

```dart
await matrix<List<int>>(
  'Sum a list',
  cases: [List.filled(100, 1), List.filled(10000, 1)],
  label: (list) => '${list.length} items',
  variants: {
    'for loop': (list) {
      var sum = 0;
      for (var i = 0; i < list.length; i++) {
        sum += list[i];
      }
      return sum;
    },
    'fold': (list) => list.fold<int>(0, (a, b) => a + b),
  },
);
```

```text
Sum a list  100 items                   10000 items
  for loop  17.11M ops/s [best]         212.24K ops/s [best]
  fold      3.32M ops/s (5.16x slower)  34.56K ops/s (6.14x slower)
```

The cases are built once, before timing starts.

## Measure speed in bytes (or anything) per second

Give a `size`, the amount of work in one run. With a size, the table shows
throughput instead of runs per second:

```dart
await matrix<List<int>>(
  'Copy bytes',
  cases: [List.filled(1024, 0), List.filled(1 << 20, 0)],
  size: (bytes) => bytes.length,  // bytes per run
  variants: {
    'List.of': (bytes) => List.of(bytes),
    'toList': (bytes) => bytes.toList(),
  },
);
```

For other units, add `metric: Metric.perSecond('chars')`, or `'items'`, or
anything else.

## Benchmark async code

Return the `Future`; microbench waits for it:

```dart
await compare('Wait', {
  'Future.value': () => Future.value(1),
  'Future.microtask': () => Future.microtask(() => 1),
});
```

## Prepare data without timing it

Build it before `compare`. For setup that must not be timed, or for
cleanup, use a class (this one needs `import 'dart:io';`):

```dart
class ReadFile extends AsyncBenchmark {
  ReadFile() : super('read');

  late File file;

  @override
  Future<void> setup() async {
    file = File('data.bin')..writeAsBytesSync(List.filled(1 << 20, 1));
  }

  @override
  Future<Object?> run() => file.readAsBytes();

  @override
  Future<void> teardown() async => file.deleteSync();
}
```

`setup` runs once before timing and `teardown` once after.

## Compare your code with another package

Put both in the same `compare`, yours first so the others are compared with
it:

```dart
await compare('Base64 encode 1 KB', {
  'mine': () => myEncode(bytes),
  'dart:convert': () => base64.encode(bytes),
});
```

Add the other package as a dev dependency too (`dart pub add dev:name`).

## Check that all versions agree

```sh
dart run benchmark/my_benchmark.dart --verify
```

Lists, maps and sets are compared by their contents.

## Run only some benchmarks

```sh
dart run benchmark/my_benchmark.dart --filter=join
```

The pattern is a regular expression, matched against
`title / group / row`.

## Save the results to a file

```sh
dart run benchmark/my_benchmark.dart --out=BENCHMARK.md   # Markdown
dart run benchmark/my_benchmark.dart --out=results.html   # HTML
```

The file extension picks the format; the tables still appear on screen.

## Run many benchmark files at once

Name each file `something_benchmark.dart` and put them under `benchmark/`:

```sh
dart run microbench --target=jit -- --quick
```

`--target=aot` (the default) compiles each to native code first, which
gives the steadiest numbers. Arguments after `--` go to every file.

## Find out if a change made things slower

```sh
dart run benchmark/my_benchmark.dart --save=before.jsonl
# ... edit your code ...
dart run benchmark/my_benchmark.dart --baseline=before.jsonl
```

The second run lists what changed, and exits with code 1 if something got
slower, so it can fail a CI job. Run both on the same machine.

## Test on the web

```sh
dart run microbench --target=js,wasm benchmark/my_benchmark.dart
```

This needs Node.js (version 22 or later for `wasm`). Speeds on the web can
be very different from the VM, so measure there if your code runs there.

## `compare` or `benchmark`?

They make the same table. These two are equivalent:

```dart
group('join', () {
  benchmark('join', () => words.join());
  benchmark('StringBuffer', () => (StringBuffer()..writeAll(words)).toString());
});

await compare('join', {
  'join': () => words.join(),
  'StringBuffer': () => (StringBuffer()..writeAll(words)).toString(),
});
```

- `benchmark` reads like a test, takes `setup` and `teardown`, and runs when
  the `runSuite` body ends (or after a plain `main` returns).
- `benchmark` in a plain `void main()` still gets the options passed to
  `dart run microbench`. `compare` sees options only inside `runSuite`
  (or `runMain`).
- `compare` runs right away and returns the table, which helps when code
  should use the results. For many inputs, use `matrix`.
