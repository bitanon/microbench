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

export 'src/bench/bench.dart' hide closureBenchmark, growBatch;
export 'src/compare.dart';
export 'src/core/deep_equals.dart';
export 'src/core/environment.dart';
export 'src/core/format.dart';
export 'src/core/measurement.dart' hide lowEndMicros;
export 'src/core/metric.dart';
export 'src/core/options.dart';
export 'src/core/stats.dart';
export 'src/diff/diff.dart';
export 'src/main/main.dart'
    hide effectiveArgs, programOptionValues, settingsFromArgs;
export 'src/renderer/renderer.dart';
export 'src/settings.dart';
export 'src/table/table.dart';
