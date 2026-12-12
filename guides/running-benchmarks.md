# Running benchmarks

One command runs everything:

```sh
dart run microbench [options] [files or folders...]
```

With no paths it finds every `*_benchmark.dart` file under `benchmark/`,
compiles each to a native executable, and runs them one at a time. Give
files to run just those, or folders to search them.

## How long to measure

| Option       | Per benchmark                    | Use it for                                    |
| ------------ | -------------------------------- | --------------------------------------------- |
| `--quick`    | about 0.1 s                      | trying things out while you write a benchmark |
| _(none)_     | about 2 s                        | everyday comparisons                          |
| `--full`     | about 2 s in each of 3 processes | close calls and numbers you will publish      |

The times are for measuring after warmup; warmup adds at least 20 ms, 100
ms or 500 ms, and lasts longer while the code is still getting faster.
`--full` runs the program in 3 processes, one after another, each
taking a third of its 120 samples, and pools them; `--processes=N` picks
another number, and splits the samples between N processes. A
benchmark whose single run takes longer than its batch is cut off by a time
budget instead, so slow benchmarks do not take forever.

Use `--quick` until the benchmark is right, then measure for real. When two
results are within a few percent, run `--full` before deciding.

## Choosing rows

```sh
dart run microbench --filter=join            # rows whose "title / group / row" matches
dart run microbench --filter='^Encode / '    # a whole group
```

The filter is a regular expression that ignores case, so `--filter=utf8`
also matches `UTF8`. Filtering out a group's first row
leaves that group without a baseline, so it shows no ratios.

## Choosing a runtime

```sh
dart run microbench --target=aot              # the default: a native executable
dart run microbench --target=jit              # the Dart VM's JIT, like `dart run`
dart run microbench --target=js,wasm          # the web compilers, on Node.js
dart run microbench --target=jit,aot,js,wasm  # all four, one after another
```

AOT is the default because it is the code your users run. Release and
profile builds are compiled ahead of time: Flutter apps in release and
profile mode, and tools built with `dart compile exe`. The JIT is what
debug builds use (Flutter in debug mode with hot reload, and `dart run`),
so it is tuned for fast edits rather than speed, and it can make code look
faster or slower than it will be once shipped.

Measure where your code runs. Pick `jit` if your code really ships on the
JIT, such as a server started with `dart run`, and `js` or `wasm` for web
apps. The same code can rank differently on each, so numbers from
different targets are never compared with each other.

The `js` and `wasm` targets need Node.js (22 or later for Wasm). File
options (`--out`, `--save`, `--baseline`) need a native target; on the web,
use `--format` to choose what is printed.

## Output

```sh
dart run microbench --format=md               # text (default), md, html or json
dart run microbench --out=BENCHMARK.md        # also write to a file; the extension picks the format
```

### Progress

While it measures, a program shows its progress on standard error, apart
from the tables: the cell being measured, what each of its benchmarks is
doing, and how long is left:

```
 ──────────────────────────────────────────────────────────────────────
 microbench · full · 3 processes · trimmed mean
 ──────────────────────────────────────────────────────────────────────
 process 2/3  █████████░░░░░░░░░░░  cell 37 of 112
 12:04 elapsed · about 19 min left · done at 23:41

 UTF-8 / decode / 1 KB                                  round 5/8  ▶ B A
   ✓ base_codecs   ██████████  120/120  2.71 us/run  ±0.2%
   ○ convertlib    █████░░░░░   60/120  1.92 us/run  ±0.4%  1.41× faster
   ● dart:convert  ████░░░░░░   47/120  2.38 us/run  ±2.4%  1.14× faster
   ◐ utf_codec     warming up 3.1 us → 2.6 us
   · hex           waiting
```

Each benchmark shows its samples so far, its time per run, how much its
samples vary (`±`: half their middle 50%, relative to their median;
yellow above 2%) and how it compares with the cell's first benchmark so
far. That `±` tells a noisy run early; it is not the table's margin,
which needs every process. Before measuring, `runMain` runs the program
once without measuring, to count its cells, so the cell count and the bar
show from the start; code outside the benchmarks runs twice, and its
prints are dropped the first time. A program that throws then, or that
measures with `measure` or `measureAll` itself, gets its count when the
first process ends. With the count, the time left and when the run should
end show as soon as the first benchmarks have warmed up: their batches
then tell how long their samples will take. Until the first process ends,
the cells after them go at the pace of the cells done so far; after it,
following how long each cell took in it. On a terminal, the display is drawn
by a separate isolate, so its clock keeps moving even while one call of a
synchronous benchmark takes many seconds. `--progress=MODE` picks how
progress shows:

| Mode    | Shows                                                                                                                                                                                     |
| ------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `auto`  | the default: `plain` when standard error is not a terminal or the `CI` variable is set, `line` on a terminal without ANSI escapes or with `TERM=dumb`, otherwise `rich`; `off` on the web |
| `rich`  | the panel above, redrawn in place; colors unless `NO_COLOR` is set                                                                                                                        |
| `line`  | one line, rewritten in place                                                                                                                                                              |
| `plain` | a line per finished cell, in ASCII, for logs and CI                                                                                                                                       |
| `off`   | nothing                                                                                                                                                                                   |

## Running a file directly

`dart run benchmark/join_benchmark.dart` works too, on the JIT, with the
default timing. Dart only gives command-line arguments to `main`, so to
pass options that way, hand them to `runMain`:

```dart
void main(List<String> args) => runMain(args, () {
      group('Join', () {
        // ...
      });
    });
```

```sh
dart run benchmark/join_benchmark.dart --quick --verify
```

The runner passes its options in the `MICROBENCH_ARGS` environment
variable as well, which is how a plain `void main()` sees them. You can set
it yourself: `MICROBENCH_ARGS=--quick dart run benchmark/join_benchmark.dart`.

## Arguments of your own

Put arguments for your program after `--`:

```sh
dart run microbench benchmark/io_benchmark.dart --quick -- --input=big.bin
```

The program receives them after a `--` as well (`--quick -- --input=big.bin`
here). `runMain` reads options up to the `--`; read your own from what
follows it:

```dart
void main(List<String> args) => runMain(args, () {
      final input = args.skip(args.indexOf('--') + 1).first;
      // ...
    });
```

## Every option

| Option                   | Effect                                                                                                                                                                                        |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `--quick` / `--full`     | shorter or longer runs (see above)                                                                                                                                                            |
| `--statistic=NAME`       | how samples become the reported time: `trimmed-mean` (default), `p10`, `median`, `fenced-mean`, `iq-mean`, `hodges-lehmann` or `mean` ([which](how-it-works.md#summarizing-the-trimmed-mean)) |
| `--batch=MS`             | the time one timed batch should take (default 50, 5 with `--quick`)                                                                                                                           |
| `--processes=N`          | measure in N processes and pool their samples (default 3 with `--full`, else 1)                                                                                                               |
| `--filter=REGEX`         | only rows whose `title / group / row` matches, ignoring case                                                                                                                                  |
| `--format=FORMAT`        | `text`, `md`, `html`, `json`, or a name you registered                                                                                                                                        |
| `--out=FILE`             | also write the tables to FILE; Markdown and HTML end with the machine they ran on                                                                                                             |
| `--verify`               | stop if the rows of a group return different results                                                                                                                                          |
| `--progress=MODE`        | how progress shows on standard error: `auto` (default), `rich`, `line`, `plain` or `off` ([more](#progress))                                                                                  |
| `--save=FILE`            | save every result as JSON lines                                                                                                                                                               |
| `--baseline=FILE`        | compare with saved results; exit code 1 on a regression                                                                                                                                       |
| `--threshold=PCT`        | smallest change `--baseline` reports (default 5)                                                                                                                                              |
| `--update=FILE`          | measure again only the groups `--filter` matches and those FILE lacks, keep FILE's other cells, and report them all ([more](#updating-part-of-a-report))                                      |
| `--merge=MODE`           | how `--update` merges a group measured again: `replace` (default), or `pool` its samples with the saved ones                                                                                  |
| `--force`                | let `--update` use a file saved with another runtime, Dart version, operating system or processor count                                                                                       |
| `--target=LIST`          | runner only: `jit`, `aot`, `js`, `wasm` (default `aot`)                                                                                                                                       |
| `--out-dir=DIR`          | runner only: where compiled files go (default `build/microbench`)                                                                                                                             |

`dart run microbench help` prints the same list, and
`dart run microbench diff` is covered in
[Regressions and CI](regressions-and-ci.md).

## Pooling separate runs

`--processes` pools processes of one run. To pool runs made separately,
save each and pool the files; every cell gets the samples of every run:

```sh
dart run microbench --save=run1.jsonl benchmark/string_benchmark.dart
dart run microbench --save=run2.jsonl benchmark/string_benchmark.dart
dart run microbench pool --out=BENCHMARK.md run1.jsonl run2.jsonl
```

Pool runs of the same program on the same machine, SDK and target, and
report the pooled result rather than the best run: picking the best of
several runs favors whichever side got lucky.

## Updating part of a report

A full report can take long to measure. After changing a few benchmarks,
measure only those, and keep the rest of the saved run:

```sh
dart run microbench --full --save=all.jsonl --out=BENCHMARK.md benchmark/string_benchmark.dart
# later, after changing the code that joins strings
dart run microbench --full --filter=join --update=all.jsonl --save=all.jsonl --out=BENCHMARK.md benchmark/string_benchmark.dart
```

With `--update=FILE`, the program runs as usual, but only some groups are
measured:

- **Whole groups.** A group is measured again, every row in every column,
  when `--filter` matches one of its rows. Its rows alternate in rounds and
  its ratios compare them, so a row measured alone would not compare
  fairly with the others.
- **What FILE lacks.** A group with a row or column FILE does not have,
  such as a benchmark you just added, is measured too, so `--update` without
  `--filter` fills in only what is new. A cell FILE saved as skipped counts
  as saved: to measure it now, filter its group.
- **The rest is kept.** Every other group shows FILE's cells. Groups the
  program no longer has are left out.

The program writes its whole report, its own headings included, so
`--out` gets a complete file; `--save` writes the merged results, here back
to the same file. A group measured again replaces FILE's cells; with
`--merge=pool` its new samples pool with the saved ones instead.

Every cell records when it was measured, so `diff` and `--baseline` list
only the cells measured again and count the others as "not measured
again". To see what an update changed, compare with the file it updated:
`--update=all.jsonl --baseline=all.jsonl --save=all.jsonl` reads the
baseline before saving.

Give each program its own file, as with `--save`. Mixing runs is only
fair on the same machine and setup. `--update` refuses
a file measured with another runtime, Dart version, operating system or
processor count (`--force` mixes them anyway). It cannot tell other
options apart: update a `--full` report with `--full`.

## For stable numbers

- Plug in a laptop and close what you can: browsers, builds, indexers.
- Run benchmarks one at a time; the runner already does.
- Compare only numbers from the same machine, SDK and target.
- If a table ends with a "varied by more than 10%" warning, run again.

[All guides](README.md) · Next: [Regressions and CI](regressions-and-ci.md)
