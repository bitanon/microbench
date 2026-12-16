// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Microbenchmarks for Dart: declare benchmarks like tests, compare
/// implementations side by side, and catch regressions.
///
/// ```dart
/// import 'package:microbench/microbench.dart';
///
/// void main() {
///   suite('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// }
/// ```
///
/// Run it with `dart run microbench --quick`. This library runs on every
/// platform, including the web. For report files, also import
/// `package:microbench/io.dart`.
library;

export 'src/benchmark.dart'
    show
        AsyncBenchmark,
        Benchmark,
        ResultMismatchError,
        SkippedBenchmark,
        SyncBenchmark;
export 'src/comparison.dart'
    show Comparison, ComparisonCell, ComparisonRow, ComparisonSuite;
export 'src/diff.dart' show BenchmarkChange, BenchmarkDiff, ChangeKind;
export 'src/engine.dart' show consume;
export 'src/format.dart'
    show
        ByteUnits,
        TimeUnit,
        formatByteRate,
        formatCount,
        formatDecimal,
        formatDuration,
        formatRatio,
        formatSize;
export 'src/formats.dart' show CsvRenderer, GoBenchRenderer;
export 'src/measurement.dart' show Measurement;
export 'src/metric.dart' show Metric;
export 'src/options.dart' show MeasureOptions;
export 'src/renderers.dart'
    show
        CellStyle,
        HtmlRenderer,
        JsonRenderer,
        MarkdownRenderer,
        Renderer,
        RichRenderer,
        TextRenderer;
export 'src/run_comparison.dart' show compareTable;
export 'src/run_main.dart' show microbench;
export 'src/settings.dart' show RunSettings;
export 'src/statistic.dart' show Statistic;
export 'src/suite.dart'
    show benchmark, setup, setupAll, suite, teardown, teardownAll;
