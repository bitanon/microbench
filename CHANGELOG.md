# 0.1.0

- Initial release, extracted from the benchmark harness shared by
  [hashlib](https://pub.dev/packages/hashlib),
  [cipherlib](https://pub.dev/packages/cipherlib) and
  [convertlib](https://pub.dev/packages/convertlib).
- `SyncBenchmark`, `AsyncBenchmark` and `SkippedBenchmark`, with
  `SyncBenchmark.from` and `AsyncBenchmark.from` for closures.
- `BenchmarkOptions` for warmup, duration and batch sizing.
- `Measurement` with median, best, worst and median absolute deviation, and
  JSON support.
- `Metric.throughput`, `Metric.rate`, `Metric.runtime` and
  `Metric.perSecond`.
- `runComparison` and `Comparison`, rendered by `MarkdownTableRenderer`,
  `HtmlTableRenderer` and `TextTableRenderer`, or serialized with `toJson`.
- `package:microbench/io.dart`: `ReportFile`, `embedFile`, `compileAndRun`
  and `environmentSummary`.
- Executables `microbench:embed` and `microbench:exe`.
