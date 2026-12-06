// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Microbenchmarks for Dart: declare benchmarks like tests, compare
/// implementations side by side, and catch regressions.
///
/// ```dart
/// import 'package:microbench/microbench.dart';
///
/// void main() {
///   group('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// }
/// ```
///
/// Run it with `dart run microbench --quick`. This library runs on every
/// platform, including the web. For report files, also import
/// `package:microbench/io.dart`.
///
/// Its `group` clashes with `package:test`'s; in a file that needs both,
/// import one of them with a prefix.
library;

export 'src/benchmark.dart'
    show
        AsyncBenchmark,
        Benchmark,
        OutputMismatchError,
        SkippedBenchmark,
        SyncBenchmark;
export 'src/compare.dart' show compare, matrix;
export 'src/comparison.dart'
    show
        Comparison,
        ComparisonCell,
        ComparisonGroup,
        ComparisonRow,
        parseComparisons;
export 'src/deep_equals.dart' show deepEquals;
export 'src/diff.dart' show BenchmarkChange, BenchmarkDiff, ChangeKind;
export 'src/engine.dart' show measureAll;
export 'src/environment.dart' show currentEnvironment, detectRuntime;
export 'src/format.dart'
    show
        formatBitRate,
        formatCount,
        formatDecimal,
        formatDuration,
        formatSize,
        ratioText;
export 'src/measurement.dart' show Measurement;
export 'src/metric.dart' show Metric;
export 'src/options.dart' show BenchmarkOptions;
export 'src/pool.dart' show poolComparisons;
export 'src/renderers.dart'
    show
        CellStyle,
        HtmlTableRenderer,
        JsonTableRenderer,
        MarkdownTableRenderer,
        TableRenderer,
        TextTableRenderer;
export 'src/run_comparison.dart' show runComparison;
export 'src/run_main.dart' show runMain;
export 'src/settings.dart' show BenchmarkSettings;
export 'src/statistic.dart' show Statistic;
export 'src/stats.dart' show mannWhitneyP;
export 'src/suite.dart' show benchmark, group;
