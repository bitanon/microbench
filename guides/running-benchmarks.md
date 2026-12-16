# Running benchmarks

One command runs everything:

```sh
dart run microbench [options] [files or folders...]
```

With no paths it finds every `*_benchmark.dart` file under `benchmark/`,
compiles each to a native executable, and runs them one at a time. Give
files to run just those, or folders to search them. In a project without
benchmarks yet, `dart run microbench init` writes a first one,
`benchmark/example_benchmark.dart`; it never writes over a file.

Every program gets the same options. A program alone writes the files of
`--save`, `--update` and `--out` itself; with several programs, the runner
writes them once the last one has run, from the tables of all of them:

- `--save=FILE` holds every program's tables, in the order they ran.
- `--update=FILE` keeps the tables of the programs that did not run, and
  each program measures and replaces only its own (see
  [Updating part of a report](#updating-part-of-a-report)).
- `--out=FILE` is written from all the tables, in its format, as
  [`report`](#writing-a-saved-run-again) would write them: one report that
  ends with one machine line, without the text the programs print between
  their tables. It takes the built-in formats only.

The runner names each program by its path in the project, in the
`MICROBENCH_PROGRAM` environment variable, and every table records it, so
`--baseline` and `--update` find a program's own tables in a file of many.
One file holds the tables of one target: with several targets, the runner
refuses these options, so give each target a run of its own.

## How long to measure

| Option    | Per benchmark                    | Use it for                                    |
| --------- | -------------------------------- | --------------------------------------------- |
| `--quick` | about 0.1 s                      | trying things out while you write a benchmark |
| _(none)_  | about 2 s                        | everyday comparisons                          |
| `--full`  | about 2 s in each of 3 processes | close calls and numbers you will publish      |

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
dart run microbench --filter=join            # rows whose "title / suite / row" matches
dart run microbench --filter='^Encode / '    # a whole suite
dart run microbench --list --filter=join     # print the rows it would pick, measuring none
```

The filter is a regular expression that ignores case, so `--filter=utf8`
also matches `UTF8`. Filtering out a suite's first row
leaves that suite without a baseline, so it shows no ratios.

`-l, --list` prints the `title / suite / row` of each row the filter
matches, one per line, and measures nothing: the program runs with its
tables and its own output left out, and no `setup` or `teardown` hook runs.
A program that measures something itself, outside a table, stops the list
there, and the list says so.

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

The `js` and `wasm` targets need Node.js (22 or later for Wasm). A
program on the web cannot write files, so it prints each file `--save` and
`--out` name between two marker lines (`#microbench:file` and
`#microbench:end`), and the runner writes it. The runner writes only the
files it was asked for, and prints any other framed text as it is. Run
without the runner, as with `node`, the program prints the marker lines with
the rest of its output.

Nor can a program on the web read a file, so the runner compares its run
with `--baseline` itself: it reads the file before the program starts,
has the program save its tables, and shows how they differ from the
program's tables in the file, failing the run on a regression, as a native
program does. `--update` needs a native target: on the web, measure every
suite again with `--save`.

A program on the web cannot start itself again either, so with
`--processes` or `--full` the runner runs it once per process and pools
their samples, as a native program does itself. It then shows the pooled
tables in the format of `--format` or the first `--out`, and writes
`--save` and `--out` from them, in built-in formats only, without the text
the program prints between its tables.

## Output

```sh
dart run microbench --format=md               # rich or text (the default), md, html or json
dart run microbench --out=BENCHMARK.md        # also write to a file; the extension picks the format
```

On a terminal, the tables show in a box, colored like the progress below:

```
╭──────────────┬────────────────────────┬──────────────────────╮
│ Hex encode   │ 64 B                   │ 1 KiB                │
├──────────────┼────────────────────────┼──────────────────────┤
│ convertlib   │ 1.28 GB/s ±0.4%      ★ │ 1.46 GB/s ±0.3%    ★ │
│ dart:convert │  800 MB/s ±3%    ↓1.6× │  731 MB/s ±0.5%  ↓2× │
╰──────────────┴────────────────────────┴──────────────────────╯
```

A green star marks the best cell of each column, and every other cell
shows how many times slower it is than that one, in red after a down
arrow. Numbers are bold and their units grey, and a margin above 2% is
yellow. The boxes of a table follow each other with no blank line between
them, and when rows appear in two or more suites, a `Geomean` line after
the last one stars the row closest to the best overall. This `rich` format
is the default when standard output is a terminal with ANSI escapes, `TERM` is not `dumb`, the `CI` variable is not set, and
neither `--format` nor `--out` names a format. Elsewhere, such as in a
file, a pipe or CI, the default is `text`, the same table without the box.
`NO_COLOR` keeps the box without colors, and a table wider than the
terminal is written as text. On the `js` and `wasm` targets, the runner
passes its terminal's width and `NO_COLOR` to the program.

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

 UTF-8 / decode / 1 KiB                                 round 5/8  ▶ B A
   ✓ base_codecs   ██████████  120/120  2.71 µs/run  ±0.2%  ↓1.41×
   ○ convertlib    █████░░░░░   60/120  1.92 µs/run  ±0.4%  ★
   ● dart:convert  ████░░░░░░   47/120  2.38 µs/run  ±2.4%  ↓1.24×
   ◐ utf_codec     warming up 3.1 µs → 2.6 µs
   · hex           waiting
```

Each benchmark shows its samples so far, its time per run, how much its
samples vary (`±`: half their middle 50%, relative to their median;
yellow above 2%) and, as in the tables, a star on the fastest benchmark of
the cell so far or how many times slower than it, such as `↓1.41×`. That
`±` tells a noisy run early; it is not the table's margin, which needs
every process. The panel lists as many benchmarks as the
terminal has room for, and one line counts the others by what they are
doing, such as `+3 more: 1 warming up · 2 warmed up`. It follows the
terminal as it is resized. Before measuring, `microbench` runs the program
once without measuring, to count its cells, so the cell count and the bar
show from the start; code outside the benchmarks runs twice, and its
prints are dropped the first time. A program that throws then, or that
measures with a benchmark's `measure` itself, gets its count when the
first process ends. With the count, the time left and when the run should
end show as soon as the first benchmarks have warmed up: their batches
then tell how long their samples will take. Until the first process ends,
the cells after them go at the pace of the cells done so far; after it,
following how long each cell took in it. On a terminal, the display is drawn
by a separate isolate, so its clock keeps moving even while one call of a
synchronous benchmark takes many seconds. `--progress=MODE` picks how
progress shows:

| Mode    | Shows                                                                                                                                                               |
| ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `auto`  | the default: `plain` when standard error is not a terminal, has no ANSI escapes or has `TERM=dumb`, or the `CI` variable is set; otherwise `rich`; `off` on the web |
| `rich`  | the panel above, redrawn in place, or one line when the terminal is too short for it; colors unless `NO_COLOR` is set                                               |
| `plain` | a line per finished cell, in ASCII, for logs and CI                                                                                                                 |
| `off`   | nothing                                                                                                                                                             |

## Running a file directly

`dart run benchmark/join_benchmark.dart` works too, on the JIT, with the
default timing. Dart only gives command-line arguments to `main`, so to
pass options that way, hand them to `microbench`:

```dart
void main(List<String> args) => microbench(args, () {
      suite('Join', () {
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

The runner also records the commit it measured. In a git checkout it
passes the hash of `HEAD` in `MICROBENCH_COMMIT`, with `+dirty` when
tracked files have changes, and saved runs keep it as `commit`. A program
started on its own records the commit only when you set the variable,
for example `MICROBENCH_COMMIT=$(git rev-parse HEAD)`. On the web the
runner passes it as the define `microbench.commit`.

## Arguments of your own

Put arguments for your program after `--`:

```sh
dart run microbench benchmark/io_benchmark.dart --quick -- --input=big.bin
```

The program receives them after a `--` as well (`--quick -- --input=big.bin`
here). `microbench` reads options up to the `--`; read your own from what
follows it:

```dart
void main(List<String> args) => microbench(args, () {
      final input = args.skip(args.indexOf('--') + 1).first;
      // ...
    });
```

## Every option

| Option                   | Effect                                                                                                                                                                                                                      |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `-q, --quick` / `--full` | shorter or longer runs (see above)                                                                                                                                                                                          |
| `-p, --processes=N`      | measure in N processes and pool their samples (default 3 with `--full`, else 1)                                                                                                                                             |
| `--samples=N`            | timed batches per benchmark, over all processes, in place of the preset's 12, 40 or 120                                                                                                                                     |
| `--warmup=MS`            | the least warmup per benchmark, in milliseconds, in place of the preset's 20, 100 or 500                                                                                                                                    |
| `--statistic=NAME`       | how samples become the reported time: `trimmed-mean` (default), `p10`, `median` or `mean` ([which](how-it-works.md#summarizing-the-trimmed-mean))                                                                           |
| `-f, --filter=REGEX`     | only rows whose `title / suite / row` matches, ignoring case                                                                                                                                                                |
| `-l, --list`             | print the `title / suite / row` of each row `--filter` matches, one per line, and measure nothing                                                                                                                           |
| `--verify`               | stop if the rows of a suite return different results                                                                                                                                                                        |
| `-b, --baseline=FILE`    | compare with this program's tables in FILE; exit code 1 on a regression                                                                                                                                                     |
| `--threshold=PCT`        | smallest change `--baseline` reports (default 5)                                                                                                                                                                            |
| `--fail-on-warning`      | exit code 1 when a table has a [warning](reading-results.md#warnings), so its numbers cannot be trusted; [notes](reading-results.md#notes) never fail a run                                                                 |
| `-s, --save=FILE`        | save every result as JSON lines                                                                                                                                                                                             |
| `--update=FILE`          | measure again only the suites `--filter` matches and those FILE lacks, keep FILE's other cells, report them all, and save them with FILE's tables of other programs to FILE, or to `--save` ([more](#updating-part-of-a-report)) |
| `--force`                | let `--update` use a file saved with another runtime, Dart version, microbench version (major.minor), operating system or processor count                                                                                   |
| `-o, --out=FILE`         | also write the tables to FILE, in the format `--format` or its extension names; Markdown and HTML end with the machine they ran on. Repeat it for more files: the first is written as the run goes, the others when it ends |
| `--format=FORMAT`        | `text`, `rich`, `md`, `html`, `json`, `csv`, `gobench`, or a name you registered (default: from the first `--out`, else `rich` on a terminal and `text` elsewhere, [more](#output))                                         |
| `--units=UNITS`          | byte rates in `si` (`852 MB/s`, the default), `iec` (`813 MiB/s`) or `bits` (`6.82 Gbit/s`); saved runs keep bytes per second ([units](reading-results.md#units))                                                           |
| `--time-unit=UNIT`       | times in `auto` (the largest unit that fits, the default), `ns`, `us` (written `µs`), `ms` or `s`                                                                                                                           |
| `--progress=MODE`        | how progress shows on standard error: `auto` (default), `rich`, `plain` or `off` ([more](#progress))                                                                                                                        |
| `-t, --target=LIST`      | runner only: `jit`, `aot`, `js`, `wasm`, or `all` for the four (default `aot`)                                                                                                                                              |
| `--out-dir=DIR`          | runner only: where compiled files go (default `build/microbench`)                                                                                                                                                           |
| `-h, --help`             | show the help                                                                                                                                                                                                               |
| `-V, --version`          | print the microbench version                                                                                                                                                                                                |

A value follows `=` or a space, so `-p3`, `-p 3`, `--processes 3` and
`--processes=3` are the same, and short flags combine, as in `-qp3`. A
mistyped option stops the run with exit code 64 and names the closest one,
such as `did you mean --processes?`.

`dart run microbench help` prints the same list,
[`report`](#writing-a-saved-run-again) writes a saved run again,
`dart run microbench init` writes a first benchmark, and
`dart run microbench diff` is covered in
[Regressions and CI](regressions-and-ci.md).

## Writing a saved run again

`dart run microbench report` writes the tables of a saved run again without
measuring them: in another format, in other units, or to several files.

```sh
dart run microbench report all.jsonl                                  # text
dart run microbench report --units=iec -o BENCHMARK.md all.jsonl      # MiB/s, in Markdown
dart run microbench report -o BENCHMARK.md -o results.html all.jsonl  # two files
```

It takes the output options of a run: each `-o, --out` gets the format its
extension names, unless `--format` names one for all, and standard output
shows the first. `--units` and `--time-unit` change only what is written;
the saved file keeps its units.

The report ends with the machine the run was measured on, which every run
saves with its tables, so a report written on another computer still names
the right one. A run saved by 0.9 has no such line, so the report builds a
shorter one from what it saved: the processor count, operating system and
Dart version.

## Updating part of a report

A full report can take long to measure. After changing a few benchmarks,
measure only those, and keep the rest of the saved run:

```sh
dart run microbench --full --save=all.jsonl --out=BENCHMARK.md benchmark/string_benchmark.dart
# later, after changing the code that joins strings
dart run microbench --full --filter=join --update=all.jsonl --out=BENCHMARK.md benchmark/string_benchmark.dart
```

With `--update=FILE`, the program runs as usual, but only some suites are
measured:

- **Whole suites.** A suite is measured again, every row in every column,
  when `--filter` matches one of its rows. Its rows alternate in rounds and
  its ratios compare them, so a row measured alone would not compare
  fairly with the others.
- **What FILE lacks.** A suite with a row or column FILE does not have,
  such as a benchmark you just added, is measured too, so `--update` without
  `--filter` fills in only what is new. A cell FILE saved as skipped counts
  as saved: to measure it now, filter its suite.
- **The rest is kept.** Every other suite shows FILE's cells. Suites the
  program no longer has are left out.

The program writes its whole report, its own headings included, so
`--out` gets a complete file, and saves the merged results back to FILE, or
to `--save` when given. A suite measured again replaces FILE's cells.

Every cell records when it was measured, so `diff` and `--baseline` list
only the cells measured again and count the others as "not measured
again". To see what an update changed, compare with the file it updated:
`--update=all.jsonl --baseline=all.jsonl` reads the baseline before
saving.

One file can hold several programs. Each program uses and replaces only
its own tables of FILE, and keeps the others, so
`dart run microbench --filter=join --update=all.jsonl` updates the
report of every program in `benchmark/`, and naming one program updates
only its tables. The tables of a program you moved, renamed or removed
stay in FILE too, beside those of its new path: save the whole run again
with `--save` to drop them. A program finds its own tables by the name the
runner gives it, so started any other way, it refuses to update a file of
several programs. Mixing runs is only fair on the same machine and setup.
`--update` refuses
a file measured with another runtime, Dart version, operating system,
processor count or microbench major.minor version, such as a file saved
by 0.9 (`--force` mixes them anyway). It cannot tell other
options apart: update a `--full` report with `--full`.

## For stable numbers

- Plug in a laptop and close what you can: browsers, builds, indexers.
- Run benchmarks one at a time; the runner already does.
- Compare only numbers from the same machine, SDK and target.
- If a table ends with a "varied by more than 10%" warning, run again.

[All guides](README.md) · Next: [Regressions and CI](regressions-and-ci.md)
