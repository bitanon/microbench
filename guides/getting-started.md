# Your first benchmark

This guide takes you from nothing to a working benchmark in about five
minutes. You need a Dart project (any folder with a `pubspec.yaml`) and
Dart 2.19 or later.

## What is a microbenchmark?

A microbenchmark times a small piece of code, such as a function or a loop,
by running it many times. Use one when you need to choose between two ways
of writing something and want to know which is faster, and by how much.

Timing code by hand with a `Stopwatch` is easy to get wrong: the first runs
are slow while Dart warms up, the clock is too coarse for short code, and
the computer is busy with other things. microbench handles all of that.

## 1. Add microbench

Run this in your project folder:

```sh
dart pub add dev:microbench
```

`dev:` makes it a _dev dependency_: you use it while developing, and it is
not shipped to the users of your package or app.

## 2. Write the benchmark

Create a folder named `benchmark` next to `lib`, and in it a file named
`join_benchmark.dart`:

```dart
import 'package:microbench/suite.dart';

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

If you have written tests with `package:test`, this will look familiar.
What each part does:

- `benchmark(name, function)` declares one thing to measure. microbench
  runs the function many times.
- `group(name, ...)` collects benchmarks that compete with each other. They
  are printed together, and compared with the **first** one in the group.
- Nothing runs while `main` is declaring things. Once `main` returns,
  microbench measures every benchmark and prints the table.
- `words` is built **once, outside the benchmarks**, so building it is not
  part of what you measure.
- Every benchmark **returns its result**. Without that, Dart may notice the
  result is never used and skip the work, and you would be timing nothing.

## 3. Run it

```sh
dart run microbench benchmark/join_benchmark.dart -- --quick
```

This compiles your file to native code, which gives the steadiest numbers,
and runs it. Options for the benchmark go after `--`; `--quick` keeps the
run short while you experiment. You will see something like this (your
numbers will differ):

```text
Join 1000 words  Rate
  StringBuffer   49.2K ops/s
  join           109.24K ops/s [best] (2.22x faster)
  + operator     3.58K ops/s (13.74x slower)
```

## 4. Read the result

- **Rate** is how many times per second each benchmark ran: higher is
  better. `49.2K ops/s` means about 49,200 runs per second.
- The **first row is the baseline**. Every other row says how it compares
  with it: `join` is 2.22 times faster than `StringBuffer`, and `+ operator`
  is 13.74 times slower.
- **`[best]`** marks the fastest row.

So for this job `join` wins, and building a string with `+` in a loop is
far slower. [Reading the results](reading-results.md) explains every mark
you may see.

## 5. Make it count

When you want numbers you can rely on, drop `--quick`, or ask for an even
longer run:

```sh
dart run microbench benchmark/join_benchmark.dart                 # about 2 s per row
dart run microbench benchmark/join_benchmark.dart -- --thorough   # about 5 s per row
```

Check that every version gives the same answer, because a fast wrong
answer is no win:

```sh
dart run microbench benchmark/join_benchmark.dart -- --quick --verify
```

If any benchmark in a group returns something different from the first
one, the run stops with an `OutputMismatchError` that shows both results.

## 6. Run all your benchmarks

As you add more files, name each one `something_benchmark.dart` and keep
them in `benchmark/`. Then one command runs them all:

```sh
dart run microbench -- --quick
```

### Running the file directly

`dart run benchmark/join_benchmark.dart` works too, with the default
settings. To pass options that way (`dart run benchmark/join_benchmark.dart
--quick`), hand `main`'s arguments to `runSuite`:

```dart
Future<void> main(List<String> args) => runSuite(args, () {
      // the same group and benchmarks as above
    });
```

Dart only gives a program's arguments to `main`, so this is the one way
for microbench to see them. `dart run microbench` passes them through
an environment variable instead, so the plain `main` needs nothing.

## Common beginner mistakes

| Mistake                                  | What happens                                            | Fix                                               |
| ---------------------------------------- | ------------------------------------------------------- | ------------------------------------------------- |
| Building test data inside the benchmark  | You time the data setup too                             | Build it once, outside `benchmark`                |
| Not returning the result                 | Dart may skip the work; the time looks impossibly small | `return` the result                               |
| Running something heavy at the same time | Numbers jump around                                     | Close other programs; run one benchmark at a time |
| Trusting a 2% difference                 | It is often just noise                                  | Look for `≈` in the table; use `--thorough`       |
| Comparing numbers from two computers     | They are not comparable                                 | Run everything on the same machine                |

## Next steps

- [Reading the results](reading-results.md): every column, mark and warning.
- [Recipes](recipes.md): async code, several input sizes, saving reports,
  checking for slowdowns in CI, and `compare`, which does all of the above
  in one call.
- [Getting trustworthy numbers](trustworthy-numbers.md): why numbers vary
  and how to keep them steady.
