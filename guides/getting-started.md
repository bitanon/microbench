# Your first benchmark

Compare three ways to join the same words, and use the result to choose
one. You need a Dart project with a `pubspec.yaml` and Dart 3.0 or later.
If you have written tests with `package:test`, most of this will look
familiar.

## 1. Add microbench

In your project folder:

```sh
dart pub add dev:microbench
```

`dev:` makes it a _dev dependency_: you use it while developing, and it is
not shipped to the users of your package or app.

## 2. Write the benchmark

Create a folder named `benchmark` next to `lib`, and in it a file named
`join_benchmark.dart`:

```dart
import 'package:microbench/microbench.dart';

void main() {
  final words = List.generate(1000, (i) => 'word$i');

  group('Join 1000 words', () {
    benchmark('StringBuffer', () {
      final sb = StringBuffer();
      for (final w in words) {
        sb.write(w);
      }
      return sb.toString();
    });
    benchmark('join', () => words.join());
    benchmark('+ operator', () {
      var s = '';
      for (final w in words) {
        s += w;
      }
      return s;
    });
  });
}
```

What each part does:

- `benchmark(name, function)` declares one thing to measure, like `test`
  declares one test. microbench calls the function many times.
- `group(name, ...)` collects benchmarks that compete with each other. They
  are printed together and compared with the **first** one in the group.
- Nothing is measured while `main` declares things. Once `main` returns,
  microbench measures every benchmark and prints a table.
- `words` is built **once, outside the benchmarks**, so building it is not
  part of what you measure.
- Every benchmark **returns its result**. Without that, the compiler may
  notice the result is unused and skip the work, and you would be timing
  nothing.

## 3. Run it

```sh
dart run microbench benchmark/join_benchmark.dart --quick
```

The runner compiles the file to a native executable and runs it.
`--quick` keeps the run short while you experiment; it takes about a
second. Your numbers will differ:

```text
Join 1000 words  Rate
  StringBuffer   49.2K ops/s
  join           109.24K ops/s [best] (2.22x faster)
  + operator     3.58K ops/s (13.74x slower)
```

## 4. Read the result

- **Rate** is how many times per second each benchmark ran: higher is
  better. `49.2K ops/s` is about 49,200 runs per second.
- The **first row is the baseline**. The others say how they compare with
  it: `join` is 2.22 times faster than `StringBuffer`, and `+ operator` is
  13.74 times slower.
- **`[best]`** marks the fastest row.

So for this job `join` wins, and building a string with `+` in a loop is
far slower. [Reading the results](reading-results.md) explains every mark
you may see.

## 5. Make it count

For numbers you can rely on, drop `--quick`; for a close call, ask for a
longer run:

```sh
dart run microbench benchmark/join_benchmark.dart              # about 1 s per row
dart run microbench benchmark/join_benchmark.dart --full   # several seconds per row
```

Check that every variant gives the same answer, because a fast wrong
answer is no win:

```sh
dart run microbench benchmark/join_benchmark.dart --quick --verify
```

If a benchmark in a group returns something different from the first one,
the run stops with an `OutputMismatchError` that shows both results, before
anything is timed.

## 6. Run all your benchmarks

As you add more, name each file `something_benchmark.dart` and keep them in
`benchmark/`. Then one command runs them all:

```sh
dart run microbench --quick
```

You can also run a file directly with `dart run
benchmark/join_benchmark.dart`. That uses the Dart VM's JIT compiler, which
debug builds use, rather than the AOT-compiled native executable that
release and profile builds ship, and it ignores options such as `--quick`
unless `main` hands them over; [Running benchmarks](running-benchmarks.md)
shows how.

## Where to go next

- [Reading the results](reading-results.md): every number and mark.
- [Writing good benchmarks](writing-benchmarks.md): inputs, setup, sizes,
  several inputs per row, async code.

[All guides](README.md)
