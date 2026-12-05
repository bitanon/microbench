// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import '../platform/platform_stub.dart'
    if (dart.library.io) '../platform/platform_io.dart' as platform;

/// How this code runs: `jit` (`dart run`), `aot` (a compiled executable),
/// `js` (dart2js) or `wasm` (dart2wasm).
///
/// Numbers from different runtimes are not comparable: AOT has no warmup,
/// and the web compilers have different costs.
String detectRuntime() => platform.runtimeName();

/// Where the benchmarks run, recorded with every comparison: the runtime
/// (see [detectRuntime]), the Dart version when known, and the UTC time.
Map<String, String> currentEnvironment() {
  final version = platform.dartVersion();
  return {
    'runtime': detectRuntime(),
    if (version != null) 'dart': version,
    'time': DateTime.now().toUtc().toIso8601String(),
  };
}
