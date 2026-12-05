// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Benchmark suites: [benchmark], [benchmarkColumns] and [group], declared
/// like `package:test` tests, and [runSuite], which measures them once
/// `main` returns or the declaration block ends.
library;

import 'dart:async';

import '../bench/bench.dart';
import '../core/metric.dart';
import '../main/main.dart';
import '../platform/platform_stub.dart'
    if (dart.library.io) '../platform/platform_io.dart' as platform;
import '../renderer/renderer.dart';
import '../settings.dart';
import '../table/table.dart';

part 'declare.dart';
part 'registered.dart';
