// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Measuring benchmarks: the [Benchmark] classes, the timing loop that keeps
/// [Measurement]s, and [measureAll] for measuring several benchmarks
/// together in alternating rounds.
library;

import 'dart:async';

import '../core/deep_equals.dart';
import '../core/format.dart';
import '../core/measurement.dart';
import '../core/metric.dart';
import '../core/options.dart';
import '../core/stats.dart';

part 'async_benchmark.dart';
part 'batches.dart';
part 'benchmark.dart';
part 'blackhole.dart';
part 'closure_benchmark.dart';
part 'measure_all.dart';
part 'session.dart';
part 'sync_benchmark.dart';
part 'warmup.dart';
