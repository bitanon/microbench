// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// A drop-in for `package:benchmark_harness`: the same `BenchmarkBase`,
/// `AsyncBenchmarkBase` and emitters, measured by microbench. Change
///
/// ```dart
/// import 'package:benchmark_harness/benchmark_harness.dart';
/// ```
///
/// to
///
/// ```dart
/// import 'package:microbench/harness.dart';
/// ```
///
/// and each `report()` prints `Name(RunTime): 12.5 us.` as before, measured
/// with microbench's warmup and trimmed mean. `--quick` and `--full` in
/// `MICROBENCH_ARGS`, which `dart run microbench` sets, change how long it
/// measures. For tables, `--save` and the rest, move to
/// `package:microbench/microbench.dart`; the migration guide shows how.
library;

export 'src/harness.dart'
    show
        AsyncBenchmarkBase,
        BenchmarkBase,
        PrintEmitter,
        PrintEmitterV2,
        ScoreEmitter,
        ScoreEmitterV2;
