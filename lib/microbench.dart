// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Microbenchmarks for Dart: measure code, compare implementations side by
/// side, and render the results as Markdown, HTML, text or JSON.
///
/// This library runs on every platform, including the web. For the
/// `benchmark` and `group` functions, import `package:microbench/suite.dart`.
/// For report files and compiled runs, also import
/// `package:microbench/io.dart`.
library;

export 'src/benchmark.dart' hide closureBenchmark;
export 'src/compare.dart';
export 'src/comparison.dart';
export 'src/diff.dart';
export 'src/environment.dart';
export 'src/format.dart';
export 'src/main.dart' hide effectiveArgs;
export 'src/measurement.dart';
export 'src/metric.dart';
export 'src/options.dart';
export 'src/renderer.dart';
export 'src/settings.dart';
export 'src/stats.dart';
