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
  cells. The first row is the baseline; `baseline: null` shows no ratios.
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

The built-in renderers are `TextRenderer` (the default),
`MarkdownRenderer`, `HtmlRenderer` and `JsonRenderer`. Pass
one as `renderer:`, or choose it on the command line with `--format` or the
`--out` file's extension.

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

## Write your own renderer

A `Renderer` returns text in three parts, so a long run can be written
while it is measured: `header`, one `suite` per suite, and `footer`. A
report that `microbench` writes ends with its `notes`, given the notes of
all its tables once each (`Note: ...` in text, `> **Note:** ...` in
Markdown and HTML, nothing by default), then its `trailer`, given one line
describing the machine (`describeEnvironment`): nothing by default, and
`> Measured on ...` in Markdown and HTML. The
[CSV renderer example](../example/custom_renderer_example.dart) is a
complete one.

To reach it from the command line, register it under a name:

```dart
Future<void> main(List<String> args) =>
    RunSettings(formats: {'csv': CsvRenderer()})
        .apply(() => microbench(args, body));
```

Now `--format=csv` picks it, and so does `--out=results.csv`. A registered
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
