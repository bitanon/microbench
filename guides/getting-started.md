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

`dev:` makes it a *dev dependency*: you use it while developing, and it is
not shipped to the users of your package or app.

## 2. Write the benchmark

Create a folder named `benchmark` next to `lib`, and in it a file named
`join_benchmark.dart`:

```dart
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => runMain(args, () async {
      final words = List.generate(1000, (i) => 'word$i');

      await compare('Join 1000 words', {
        'StringBuffer': () {
          final sb = StringBuffer();
          for (final w in words) {
            sb.write(w);
          }
          return sb.toString();
        },
        'join': () => words.join(),
        '+ operator': () {
          var s = '';
          for (final w in words) {
            s += w;
          }
          return s;
        },
      });
    });
```

What each part does:

- `runMain(args, ...)` reads options from the command line, such as
  `--quick`. You can leave it out and call `compare` directly, but then the
  options don't work.
- `compare` takes a title and a map from a name to a function. It runs each
  function many times and prints a table.
- `words` is built **once, outside the functions**, so building it is not
  part of what you measure.
- Every function **returns its result**. Without that, Dart may notice the
  result is never used and skip the work, and you would be timing nothing.

## 3. Run it

```sh
dart run benchmark/join_benchmark.dart --quick
```

`--quick` keeps the run short while you experiment. You will see something
like this (your numbers will differ):

```text
Join 1000 words  Rate
  StringBuffer   49.32K ops/s
  join           109.51K ops/s [best] (2.22x faster)
  + operator     3.62K ops/s (13.63x slower)
```

## 4. Read the result

- **Rate** is how many times per second each function ran: higher is
  better. `49.32K ops/s` means about 49,320 runs per second.
- The **first row is the baseline**. Every other row says how it compares
  with it: `join` is 2.22 times faster than `StringBuffer`, and `+ operator`
  is 13.63 times slower.
- **`[best]`** marks the fastest row.

So for this job `join` wins, and building a string with `+` in a loop is
far slower. [Reading the results](reading-results.md) explains every mark
you may see.

## 5. Make it count

When you want numbers you can rely on, drop `--quick`, or ask for an even
longer run:

```sh
dart run benchmark/join_benchmark.dart              # about 2 s per row
dart run benchmark/join_benchmark.dart --thorough   # about 5 s per row
```

Check that every version gives the same answer, because a fast wrong
answer is no win:

```sh
dart run benchmark/join_benchmark.dart --quick --verify
```

If any function returns something different from the first one, the run
stops with an `OutputMismatchError` that shows both results.

## Common beginner mistakes

| Mistake | What happens | Fix |
|---|---|---|
| Building test data inside the function | You time the data setup too | Build it once, before `compare` |
| Not returning the result | Dart may skip the work; the time looks impossibly small | `return` the result |
| Running something heavy at the same time | Numbers jump around | Close other programs; run one benchmark at a time |
| Trusting a 2% difference | It is often just noise | Look for `≈` in the table; use `--thorough` |
| Comparing numbers from two computers | They are not comparable | Run everything on the same machine |

## Next steps

- [Reading the results](reading-results.md): every column, mark and warning.
- [Recipes](recipes.md): async code, several input sizes, saving reports,
  checking for slowdowns in CI.
- [Getting trustworthy numbers](trustworthy-numbers.md): why numbers vary
  and how to keep them steady.
