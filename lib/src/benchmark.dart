// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'engine.dart';
import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'options.dart';

/// A named piece of code to measure.
///
/// Extend [SyncBenchmark] or [AsyncBenchmark], or wrap a closure with
/// [SyncBenchmark.from] or [AsyncBenchmark.from]. Use [SkippedBenchmark] to
/// keep a row in a comparison without measuring it.
///
/// {@category Declaring}
abstract class Benchmark {
  /// Creates a benchmark labeled [name] that processes [size] units per run.
  const Benchmark(this.name, [this.size = 0]);

  /// The label shown in reports, such as a library or variant name.
  final String name;

  /// Units processed per run: bytes for [Metric.throughput], or any unit
  /// with [Metric.perSecond]. Leave it 0 when only time or rate matter.
  final int size;

  /// Measures this benchmark with [options].
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]);

  /// Measures this benchmark and prints one line with the result, like
  /// `benchmark_harness`'s `report()`.
  ///
  /// Parameters:
  /// - [options]: timing parameters.
  /// - [metric]: what the line reports: throughput when [size] is set,
  ///   otherwise runs per second.
  /// - [log]: where the line goes, [print] by default.
  Future<Measurement> report({
    MeasureOptions options = MeasureOptions.standard,
    Metric? metric,
    void Function(String line) log = print,
  }) async {
    final result = await measure(options);
    // The size is read from the result: it may be known only after setup.
    final m = metric ?? (result.size > 0 ? Metric.throughput : Metric.rate);
    log('$name: ${m.format(result)} | $result');
    return result;
  }

  /// Measures this benchmark together with [others], in alternating rounds,
  /// and prints one line per benchmark comparing it with this one.
  ///
  /// The best result is marked `[best]`. Each of [others] shows how many
  /// times faster or slower it is than this benchmark, even `1x` when the
  /// two are equal to two decimals.
  ///
  /// Parameters:
  /// - [others]: the benchmarks to compare with this one.
  /// - [options]: timing parameters.
  /// - [metric]: what to compare: throughput when [size] is set, otherwise
  ///   runs per second.
  /// - [verify]: first check that all benchmarks return equal results.
  /// - [alpha]: unused; every ratio is shown.
  /// - [log]: where the lines go, [print] by default.
  ///
  /// Throws:
  /// - [ResultMismatchError] if [verify] is set and results differ.
  Future<List<Measurement>> compareWith(
    List<Benchmark> others, {
    MeasureOptions options = MeasureOptions.standard,
    Metric? metric,
    bool verify = false,
    @Deprecated('Unused; every ratio is shown') double alpha = 0.05,
    void Function(String line) log = print,
  }) async {
    final all = [this, ...others];
    final results = [
      for (final r in await measureAll(all, options: options, verify: verify))
        r!,
    ];
    final m =
        metric ?? (results.first.size > 0 ? Metric.throughput : Metric.rate);
    final scores = [for (final r in results) m.score(r)];
    var best = scores.first;
    for (final s in scores) {
      if (s > best) best = s;
    }
    for (var i = 0; i < all.length; i++) {
      var line = '${all[i].name}: ${m.format(results[i])}';
      if (scores[i] == best) line += ' [best]';
      if (i > 0) line += formatRatio(scores[i], scores.first, ' (', ')');
      log(line);
    }
    return results;
  }
}

/// A benchmark whose [run] is synchronous.
///
/// {@category Declaring}
abstract class SyncBenchmark extends Benchmark {
  /// Creates a benchmark labeled [name] that processes [size] units per run.
  const SyncBenchmark(super.name, [super.size = 0]);

  /// Wraps [run] as a benchmark, with optional untimed [setup] and
  /// [teardown].
  factory SyncBenchmark.from(
    String name,
    Object? Function() run, {
    int size,
    void Function()? setup,
    void Function()? teardown,
  }) = _FunctionSyncBenchmark;

  /// The code to measure. Return its result, so it cannot be optimized away.
  Object? run();

  /// Untimed code that runs once before measuring.
  void setup() {}

  /// Untimed code that runs once after measuring, even if [run] throws.
  void teardown() {}

  @override
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]) {
    return Future.value(measureSync(options));
  }

  /// Measures this benchmark synchronously with [options].
  Measurement measureSync([
    MeasureOptions options = MeasureOptions.standard,
  ]) {
    return measureSyncBenchmark(this, options);
  }
}

final class _FunctionSyncBenchmark extends SyncBenchmark {
  _FunctionSyncBenchmark(
    String name,
    this._run, {
    int size = 0,
    void Function()? setup,
    void Function()? teardown,
  })  : _setup = setup,
        _teardown = teardown,
        super(name, size);

  final Object? Function() _run;
  final void Function()? _setup;
  final void Function()? _teardown;

  @override
  Object? run() => _run();

  @override
  void setup() => _setup?.call();

  @override
  void teardown() => _teardown?.call();
}

/// The closure that [benchmark] runs, if it is one made by
/// [SyncBenchmark.from]: the engine calls it directly, one call a run
/// instead of [SyncBenchmark.run] and then the closure.
Object? Function()? closureOf(SyncBenchmark benchmark) =>
    benchmark is _FunctionSyncBenchmark ? benchmark._run : null;

/// A benchmark whose [run] is asynchronous. Every run is awaited before the
/// next one starts.
///
/// {@category Declaring}
abstract class AsyncBenchmark extends Benchmark {
  /// Creates a benchmark labeled [name] that processes [size] units per run.
  const AsyncBenchmark(super.name, [super.size = 0]);

  /// Wraps [run] as a benchmark, with optional untimed [setup] and
  /// [teardown].
  factory AsyncBenchmark.from(
    String name,
    Future<Object?> Function() run, {
    int size,
    Future<void> Function()? setup,
    Future<void> Function()? teardown,
  }) = _FunctionAsyncBenchmark;

  /// The code to measure. Return its result, so it cannot be optimized away.
  Future<Object?> run();

  /// Untimed code that runs once before measuring.
  Future<void> setup() async {}

  /// Untimed code that runs once after measuring, even if [run] throws.
  Future<void> teardown() async {}

  @override
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]) async {
    return (await measureAll([this], options: options)).first!;
  }
}

final class _FunctionAsyncBenchmark extends AsyncBenchmark {
  _FunctionAsyncBenchmark(
    String name,
    this._run, {
    int size = 0,
    Future<void> Function()? setup,
    Future<void> Function()? teardown,
  })  : _setup = setup,
        _teardown = teardown,
        super(name, size);

  final Future<Object?> Function() _run;
  final Future<void> Function()? _setup;
  final Future<void> Function()? _teardown;

  @override
  Future<Object?> run() => _run();

  @override
  Future<void> setup() async => _setup?.call();

  @override
  Future<void> teardown() async => _teardown?.call();
}

/// A benchmark over a closure that may return a [Future]: measured as async
/// if its first run returns one, as sync otherwise. `benchmark` builds
/// these.
final class ClosureBenchmark extends Benchmark {
  /// Creates a benchmark of [run], with optional untimed [setup] and
  /// [teardown].
  const ClosureBenchmark(
    String name,
    this.run, {
    int size = 0,
    this.setup,
    this.teardown,
  }) : super(name, size);

  /// The code to measure.
  final FutureOr<Object?> Function() run;

  /// Untimed code that runs once before measuring.
  final FutureOr<void> Function()? setup;

  /// Untimed code that runs once after measuring.
  final FutureOr<void> Function()? teardown;

  @override
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]) async {
    return (await measureAll([this], options: options)).first!;
  }
}

/// A placeholder that keeps a row in a comparison without measuring it, for
/// example when a library does not support one column's input. Its cell is
/// left empty and takes no part in the ranking.
///
/// {@category Declaring}
final class SkippedBenchmark extends Benchmark {
  /// Creates a placeholder for the row [name], with an optional [reason].
  const SkippedBenchmark(super.name, [this.reason]);

  /// Why this benchmark is not measured, for the reader of the code.
  final String? reason;

  /// Always throws: a skipped benchmark has nothing to measure.
  ///
  /// Throws:
  /// - [UnsupportedError] always.
  @override
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]) {
    throw UnsupportedError(
        '$name is skipped${reason == null ? '' : ': $reason'}');
  }
}

/// Thrown when benchmarks that should compute the same thing return
/// different results, under `--verify` or a `verify` argument.
///
/// {@category Measuring}
final class ResultMismatchError extends Error {
  /// Creates an error for [name] returning [actual] where [baselineName]
  /// returned [expected].
  ResultMismatchError(
    this.baselineName,
    this.expected,
    this.name,
    this.actual,
  );

  /// The benchmark whose result the others are checked against.
  final String baselineName;

  /// The result of [baselineName].
  final Object? expected;

  /// The benchmark with a different result.
  final String name;

  /// The result of [name].
  final Object? actual;

  @override
  String toString() => 'ResultMismatchError: "$name" returned '
      '${_preview(actual)}, but "$baselineName" returned '
      '${_preview(expected)}';
}

String _preview(Object? value) {
  final text = '$value';
  return text.length <= 80 ? text : '${text.substring(0, 77)}...';
}
