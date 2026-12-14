# Migrating to microbench 0.10

microbench 0.10.0 renames most of its API and removes the parts few
programs used. Most programs need only the search-and-replace table below.
Runs saved by 0.9 still load, so your baselines keep working.

## Renamed

Replace each name on the left with the one on the right. The new names
also end a clash: `suite` no longer hides `package:test`'s `group`, so a
file can import both without a prefix or `hide`.

| 0.9                                           | 0.10                                          |
| --------------------------------------------- | --------------------------------------------- |
| `runMain(args, body)`                         | `microbench(args, body)`                      |
| `group(name, body)`                           | `suite(name, body)`                           |
| `runComparison(groups: ...)`                  | `compareTable(suites: ...)`                   |
| `BenchmarkOptions`                            | `MeasureOptions`                              |
| `BenchmarkSettings`                           | `RunSettings`                                 |
| `Benchmark.measureRate()`                     | `Benchmark.report()`                          |
| `Benchmark.measureDiff(others)`               | `Benchmark.compareWith(others)`               |
| `OutputMismatchError`                         | `ResultMismatchError`                         |
| `Measurement.rate`                            | `Measurement.runsPerSecond`                   |
| `Measurement.speed`                           | `Measurement.throughput`                      |
| `parseComparisons(text)`                      | `Comparison.parseAll(text)`                   |
| `ComparisonGroup`                             | `ComparisonSuite`                             |
| `Comparison.groups`, `Comparison.groupHeader` | `Comparison.suites`, `Comparison.suiteHeader` |
| `TableRenderer`                               | `Renderer`                                    |
| `TableRenderer.group(table, group)`           | `Renderer.suite(table, suite)`                |
| `TextTableRenderer`                           | `TextRenderer`                                |
| `MarkdownTableRenderer`                       | `MarkdownRenderer`                            |
| `HtmlTableRenderer`                           | `HtmlRenderer`                                |
| `JsonTableRenderer`                           | `JsonRenderer`                                |
| `ratioText`                                   | `formatRatio`                                 |
| `environmentSummary()` (`io.dart`)            | `describeEnvironment()`                       |
| `formatBitRate(x)`                            | `formatByteRate(x, ByteUnits.bits)`           |

Messages say "suite" where they said "group", for example
`Suite "Encode" has 2 benchmarks in column 1 but 1 in column 0`.

## Removed

| 0.9                                                           | 0.10                                                                                                             |
| ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `compare(title, {name: f})`                                   | `suite(title, () { benchmark(name, f); })`, or `compareTable` for the table in code                              |
| `matrix(name, cases: ..., variants: ...)`                     | a `suite` that declares `benchmark(variant, () => f(input), column: '$input')` for each variant and input        |
| `microbench pool a.jsonl b.jsonl`                             | `--processes=N`, which pools the samples of N processes in one run; `microbench report` writes a saved run again |
| `--merge=pool`                                                | none: `--update` replaces the cells of the suites it measures again                                              |
| `--statistic=iq-mean`, `hodges-lehmann` or `fenced-mean`      | `trimmed-mean` (the default), `median`, `p10` or `mean`                                                          |
| `--batch=MS`                                                  | `MeasureOptions(batchTarget: ...)` in code                                                                       |
| `--progress=line`                                             | `--progress=rich` (one line when the panel does not fit) or `--progress=plain`                                   |
| `measureAll`, `deepEquals`, `mannWhitneyP`, `poolComparisons` | none: the tables measure, verify and test the samples themselves                                                 |
| `currentEnvironment()`, `detectRuntime()`                     | `table.environment`, whose `runtime` key names the runtime                                                       |

`compare` returned the measured table. To keep using it in code, call
`compareTable`:

```dart
// 0.9
final table = await compare('Join', {'join': join});

// 0.10
final table = await compareTable(
  columns: ['Rate'],
  metric: Metric.rate,
  suites: {'Join': (_) => [SyncBenchmark.from('join', join)]},
);
```

## Changed behavior

| 0.9                                                       | 0.10                                                                                                        |
| --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| `compareTable` writes Markdown by default                 | it writes text; pass `renderer: MarkdownRenderer()`, `--format=md` or `--out=FILE.md`                       |
| `--update=FILE --save=FILE`                               | `--update=FILE`, which saves back to FILE                                                                   |
| only `--name=value`                                       | also `--name value` and short forms such as `-p 3`; `--name=value` still works                              |
| throughput in bits per second: `6.82 Gbps`                | bytes per second: `852 MB/s`; `--units=bits` (or `RunSettings(units: ByteUnits.bits)`) writes `6.82 Gbit/s` |
| times in `us`                                             | `µs`                                                                                                        |
| `8.57K ops/s`, `formatCount(1500)` is `1.5K`              | `8.57 kops/s`, `1.5k`                                                                                       |
| rates and sizes with 2 decimals: `22.47 Mbps`, `127.39MB` | 3 significant digits: `22.5 Mbit/s`, `127 MiB`                                                              |
| `formatSize(1536)` is `1.5KB`                             | `1.5 KiB`                                                                                                   |
| a JIT run prints only the table                           | it also prints a `Note:` line; Markdown and HTML reports add the peak memory to `> Measured on`             |

## Saved runs

- **0.9 files load.** 0.10 writes the keys `suites` and `suiteHeader`, and
  still reads 0.9's `groups` and `groupHeader`. `--baseline` and
  `microbench diff` accept files saved by 0.9, and note that another
  version measured them. `--update` refuses them unless you pass
  `--force`, since a report should not mix two versions' numbers.
- **Your own tools** that read the JSON must read `suites` and
  `suiteHeader` in files saved by 0.10.
- **The machine is saved.** Each table's `environment` gains `summary`,
  the `> Measured on` line, which `microbench report` writes. A 0.9 file
  gets a shorter line built from its `cpus`, `os`, `dart` and `runtime`.
- **More is saved.** Each table starts with `"schema": 1`, and its
  `environment` gains `microbench` (the version), `asserts` (`on` or
  `off`), `timer` (the clock's step, such as `100 ns`) and, when known,
  `commit`. On the VM, the last table's `environment` also has
  `peakRss`, the program's peak memory in bytes. 0.10 refuses a file of
  a newer schema.
- **Units are not saved.** Files keep bytes per second and microseconds,
  so a 0.9 file shows `MB/s` when 0.10 renders it.
- **Column labels made with `formatSize`** change with it (`1KB` becomes
  `1 KiB`), and cells match by label: until you measure under the new
  labels, `--update` measures those columns again and `--baseline` lists
  their cells as removed and added. Relabel at your next full run.
- **Removed statistics.** A file saved with `iq-mean`, `hodges-lehmann` or
  `fenced-mean` loads summarized again from its samples by the trimmed
  mean, so its numbers can move slightly. A file saved without samples
  cannot be summarized again, and loading it fails.
