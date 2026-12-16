# Custom tables and reports

For a report with several tables, such as a README section comparing your
package with others, build tables with `compareTable`, and write them with
the renderer and file of your choice.

## Build a table

`compareTable` takes column headers, and for each suite a function that
returns that column's benchmarks, one per row:

```dart
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => microbench(args, () async {
      final sizes = [32, 1024, 1 << 20];
      final inputs = {for (final n in sizes) n: Uint8List(n)};
      await compareTable(
        title: 'Encoding',
        suiteHeader: 'Codec',
        rowHeader: 'Library',
        columns: [for (final n in sizes) formatSize(n)],
        suites: {
          'Base64': (column) {
            final bytes = inputs[sizes[column]]!;
            return [
              SyncBenchmark.from('mine', () => myBase64(bytes),
                  size: bytes.length),
              SyncBenchmark.from('dart:convert', () => base64.encode(bytes),
                  size: bytes.length),
            ];
          },
          'Hex': (column) {
            final bytes = inputs[sizes[column]]!;
            return [
              SyncBenchmark.from('mine', () => myHex(bytes),
                  size: bytes.length),
              // A library that cannot handle 1 MB keeps its row, but the
              // cell stays empty.
              if (bytes.length > 1024)
                const SkippedBenchmark('other', 'no large inputs')
              else
                SyncBenchmark.from('other', () => otherHex(bytes),
                    size: bytes.length),
            ];
          },
        },
      );
    });
```

- A suite function runs once per column, just before that column is
  measured, so large inputs can be built there and freed afterwards.
- It returns the same rows, in the same order, for every column; row names
  come from the first column. A `SkippedBenchmark` keeps a row aligned.
- The rows of one column are measured together, taking turns (see
  [How microbench measures](how-it-works.md)), and each column ranks its own
  cells. The first row is the baseline that Markdown, HTML and CSV
  compare the others with; `baseline: null` shows no ratios there. Text
  and terminal tables compare each cell with the best of its column.
- `metric:` picks what the cells show: `Metric.throughput` (the default,
  from `size`), `Metric.rate`, `Metric.runtime`, or
  `Metric.perSecond('items')`.
- With `out:`, the table is written as it is measured: the header first,
  then each suite as soon as it finishes.

## Read the result

`compareTable` returns a `Comparison`. Its `suites` hold `rows`, whose
`cells` are the `Measurement`s, `null` where skipped. For a cell's ranking,
ask the table:

```dart
final cell = table.cell(suite, row, column);
cell.isBest;     // best in its suite and column
cell.ratio;      // score / baseline's score: 2.0 is twice as good
cell.isSimilar;  // the difference from the baseline is not significant
```

`table.warnings` lists the same warnings the renderers print, and
`table.notes` the [notes](reading-results.md#notes): how the run differs
from a release build, such as running on the JIT.

## Choose the output

The built-in renderers are `TextRenderer` (the default), `RichRenderer`
(the default on a terminal), `MarkdownRenderer`, `HtmlRenderer`,
`JsonRenderer`, and for other tools `CsvRenderer` and `GoBenchRenderer`.
Pass one as `renderer:`, or choose it on the command line with `--format`
or the `--out` file's extension.

`RichRenderer` draws each suite in a box, with colors, for a terminal
([what it shows](running-benchmarks.md#output)). `microbench` picks it only
for its own output on a terminal: a `compareTable` writing to an `out:` of
yours gets text unless you pass `renderer:`. Its options:

```dart
const RichRenderer(
  color: false, // the box without ANSI colors, as with NO_COLOR
  width: 100,   // a suite wider than 100 columns is written as text
  margins: false,
);
```

Markdown and HTML cells show a bar and marks. `CellStyle` changes them:

```dart
const MarkdownRenderer(
  style: CellStyle(barWidth: 0, bestMark: '*'), // no bars, a plain mark
  headingLevel: 2,                              // "## title"
  showWarnings: false,
  showEnvironment: false,                       // no "Measured on" line
);
```

HTML tables render inside Markdown files too, and handle long suite names
better on GitHub.

## Formats for other tools

`--format=csv`, or an `--out` file ending in `.csv`, writes one line per
measured cell for a spreadsheet or a script:

```text
title,suite,row,column,ns_per_run,margin_pct,size,ratio,samples,runs,outliers
Hex,encode,convertlib,1 KiB,1465.2,0.4,1024,,120,81840,3
Hex,encode,dart:convert,1 KiB,2930.4,0.6,1024,0.5,120,40920,1
```

Values are in base units whatever `--units` says: nanoseconds per run, the
margin as a percentage of the time, and `ratio` as the score divided by
the baseline row's. Fields with a comma, a quote or a line break are
quoted. A program with several tables writes the header line before each.

`--format=gobench` writes the format of Go's `testing` package, which
[benchstat](https://pkg.go.dev/golang.org/x/perf/cmd/benchstat) and
services that track benchmarks read:

```text
os: windows
microbench: 0.10.0
Unit MB/s better=higher

statistic: trimmed-mean
BenchmarkHex/encode/convertlib/1_KiB 682 1465.2 ns/op 698.9 MB/s
```

- There is one line per sample: the runs in the sample, the time of one
  run, and `MB/s` (10⁶ bytes per second) for a throughput table.
- The name joins the title, suite, row and column. Spaces and `/` inside a
  part become `_`. A column labelled `key=value`, such as `size=64`, stays
  a part that benchstat can group by.
- The saved environment and the statistic are written as `key: value`
  lines.

```sh
dart run microbench report --format=gobench before.jsonl > before.txt
dart run microbench report --format=gobench after.jsonl > after.txt
benchstat before.txt after.txt
```

benchstat takes every sample as independent, so its interval is narrower
than the margin microbench reports for a run of several processes. For a
verdict that knows about processes, use `microbench diff`.

## Write your own renderer

A `Renderer` returns text in three parts, so a long run can be written
while it is measured: `header`, one `suite` per suite, and `footer`. A
report that `microbench` writes ends with its `notes`, given the notes of
all its tables once each (`Note: ...` in text, `> **Note:** ...` in
Markdown and HTML, nothing by default), then its `trailer`, given one line
describing the machine (`describeEnvironment`): nothing by default, and
`> Measured on ...` in Markdown and HTML. The built-in `footer`s show the
table's `warnings`, and a geometric mean per row: the Markdown and HTML
ones the table's `geomeans`, against the baseline, and the text and
terminal ones against the row closest to the best overall. A renderer of
your own can show them too. The
[TSV renderer example](../example/custom_renderer_example.dart) is a
complete one.

To reach it from the command line, register it under a name:

```dart
Future<void> main(List<String> args) =>
    RunSettings(formats: {'tsv': TsvRenderer()})
        .apply(() => microbench(args, body));
```

Now `--format=tsv` picks it, and so does `--out=results.tsv`. A registered
name may replace a built-in one.

## Settings for a block of code

`RunSettings(...).apply(body)` sets defaults for every comparison in
`body`: timing `options`, a row `filter`, the `renderer`, the `out` sink, and
`verify`. An argument given to a single call still wins. `onComparison`
receives each finished table, for example to collect them:

```dart
final tables = <Comparison>[];
await RunSettings(
  options: MeasureOptions.quick,
  onComparison: tables.add,
).apply(() async {
  await compareTable(title: 'a', columns: [...], suites: {...});
  await compareTable(title: 'b', columns: [...], suites: {...});
});
```

`microbench` is built on the same mechanism: it reads the command line and
applies the result. Inside it, `RunSettings.current.out` is where the
tables go, so a report can add its own lines:

```dart
Future<void> main(List<String> args) => microbench(args, () async {
      RunSettings.current.out!.writeln('## Benchmarks\n');
      await compareTable(...);
    });
```

## Report files

`package:microbench/io.dart` (native only) adds two helpers:

- `ReportFile(path)`: a `StringSink` that writes through to a file and
  echoes to the console. Each write reaches the disk at once, so an
  interrupted run keeps what it measured.
- `describeEnvironment()`: one line naming the number of logical
  processors, the operating system, and the Dart version and runtime, for
  the report's footer. It leaves out the processor's model, which only a
  command reports, and running one from a benchmark program can slow down
  the code it measures: name the machine in your own text when it matters.

From the command line, `--out` writes the tables, and a Markdown or HTML
file ends with that line, as `> Measured on ...`:

```sh
dart run microbench --full --format=html --out=BENCHMARK.md benchmark/report.dart
```

The [report example](../example/report_example.dart) writes a report with
its own heading and footer from code.

[All guides](README.md) · Next: [Migrating from benchmark_harness](migrating-from-benchmark-harness.md)
