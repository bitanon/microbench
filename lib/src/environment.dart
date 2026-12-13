// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;

/// How this code runs: `jit` (`dart run`), `aot` (a compiled executable),
/// `js` (dart2js) or `wasm` (dart2wasm).
///
/// Numbers from different runtimes are not comparable: AOT has no warmup,
/// and the web compilers have different costs.
String detectRuntime() => platform.runtimeName();

/// Where the benchmarks run, recorded with every comparison: the runtime
/// (see [detectRuntime]); the Dart version, operating system and number of
/// logical processors when `dart:io` can tell, and the line that ends a
/// report (`summary`, see `describeEnvironment`); and the UTC time.
///
/// `microbench diff` warns when two runs differ in runtime, Dart version or
/// operating system, since their times are then not comparable.
Map<String, String> currentEnvironment() {
  return {
    'runtime': detectRuntime(),
    ...platform.describe(),
    if (platform.environmentLine() case final line?) 'summary': line,
    'time': DateTime.now().toUtc().toIso8601String(),
  };
}
