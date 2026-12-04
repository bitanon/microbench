// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'options.dart';

/// Receives every benchmark result, so the compiler cannot treat the
/// benchmarked work as dead code and remove it. It is written on every run
/// and read once after measuring (see [_keepAlive]).
Object? _blackhole;

/// Reads [_blackhole] through a comparison the compiler cannot fold away,
/// so every store to it must happen.
void _keepAlive() {
  if (identical(_blackhole, _keepAlive)) {
    print(_blackhole); // coverage:ignore-line
  }
}

/// A named piece of code to measure.
///
/// Extend [SyncBenchmark] or [AsyncBenchmark], or wrap a closure with
/// [SyncBenchmark.from] or [AsyncBenchmark.from]. Use [SkippedBenchmark] to
/// keep a row in a comparison without measuring it.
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
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]);

  /// Measures this benchmark and logs one line with the result.
  ///
  /// Parameters:
  /// - [options]: timing parameters.
  /// - [metric]: what the line reports, throughput by default.
  /// - [log]: where the line goes, [print] by default.
  Future<Measurement> measureRate({
    BenchmarkOptions options = BenchmarkOptions.standard,
    Metric metric = Metric.throughput,
    void Function(String line) log = print,
  }) async {
    final result = await measure(options);
    log('$name: ${metric.format(result)} | $result');
    return result;
  }

  /// Measures this benchmark, then each of [others], and logs one line per
  /// benchmark comparing it with this one.
  ///
  /// The best result is marked `[best]`, and each of [others] shows how many
  /// times faster or slower it is than this benchmark.
  ///
  /// Parameters:
  /// - [others]: the benchmarks to compare with this one.
  /// - [options]: timing parameters.
  /// - [metric]: what to compare, throughput by default.
  /// - [log]: where the lines go, [print] by default.
  Future<List<Measurement>> measureDiff(
    List<Benchmark> others, {
    BenchmarkOptions options = BenchmarkOptions.standard,
    Metric metric = Metric.throughput,
    void Function(String line) log = print,
  }) async {
    final all = [this, ...others];
    final results = <Measurement>[];
    for (final benchmark in all) {
      results.add(await benchmark.measure(options));
    }
    final scores = [for (final r in results) metric.score(r)];
    var best = scores.first;
    for (final s in scores) {
      if (s > best) best = s;
    }
    for (var i = 0; i < all.length; i++) {
      var line = '${all[i].name}: ${metric.format(results[i])}';
      if (scores[i] == best) line += ' [best]';
      if (i > 0) line += ratioText(scores[i], scores.first, ' (', ')');
      log(line);
    }
    return results;
  }
}

/// `2.5x faster` or `2.5x slower` for [score] against [baseline], wrapped in
/// [prefix] and [suffix]; empty when either is not positive or they are
/// equal to two decimals.
String ratioText(
  double score,
  double baseline, [
  String prefix = '',
  String suffix = '',
]) {
  if (score <= 0 || baseline <= 0) return '';
  final faster = score >= baseline;
  final ratio = faster ? score / baseline : baseline / score;
  final text = formatDecimal(ratio);
  if (text == '1') return '';
  return '$prefix${text}x ${faster ? 'faster' : 'slower'}$suffix';
}

/// A benchmark whose [run] is synchronous.
abstract class SyncBenchmark extends Benchmark {
  /// Creates a benchmark labeled [name] that processes [size] units per run.
  const SyncBenchmark(super.name, [super.size = 0]);

  /// Wraps [run] as a benchmark, with optional unmeasured [setup] and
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

  /// Unmeasured code that runs once before measuring.
  void setup() {}

  /// Unmeasured code that runs once after measuring, even if [run] throws.
  void teardown() {}

  @override
  Future<Measurement> measure([
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) {
    return Future.value(measureSync(options));
  }

  /// Measures this benchmark synchronously with [options].
  Measurement measureSync([
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) {
    final warmupMicros = options.warmup.inMicroseconds;
    final durationMicros = options.duration.inMicroseconds;
    final watch = Stopwatch()..start();
    setup();
    try {
      _blackhole = run();

      var runs = 0;
      var micros = 0;
      while (micros < warmupMicros) {
        watch.reset();
        _blackhole = run();
        _blackhole = run();
        micros += watch.elapsedMicroseconds;
        runs += 2;
      }

      final batch = options.batchSize(runs, micros);
      final samples = <double>[];
      micros = 0;
      do {
        watch.reset();
        for (var i = 0; i < batch; ++i) {
          _blackhole = run();
        }
        final elapsed = watch.elapsedMicroseconds;
        samples.add(elapsed / batch);
        micros += elapsed;
      } while (micros < durationMicros);

      _keepAlive();
      return Measurement.fromSamples(
        samples,
        rounds: samples.length * batch,
        size: size,
      );
    } finally {
      teardown();
    }
  }
}

/// A benchmark whose [run] is asynchronous. Every run is awaited before the
/// next one starts.
abstract class AsyncBenchmark extends Benchmark {
  /// Creates a benchmark labeled [name] that processes [size] units per run.
  const AsyncBenchmark(super.name, [super.size = 0]);

  /// Wraps [run] as a benchmark, with optional unmeasured [setup] and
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

  /// Unmeasured code that runs once before measuring.
  Future<void> setup() async {}

  /// Unmeasured code that runs once after measuring, even if [run] throws.
  Future<void> teardown() async {}

  @override
  Future<Measurement> measure([
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) async {
    final warmupMicros = options.warmup.inMicroseconds;
    final durationMicros = options.duration.inMicroseconds;
    final watch = Stopwatch()..start();
    await setup();
    try {
      _blackhole = await run();

      var runs = 0;
      var micros = 0;
      while (micros < warmupMicros) {
        watch.reset();
        _blackhole = await run();
        _blackhole = await run();
        micros += watch.elapsedMicroseconds;
        runs += 2;
      }

      final batch = options.batchSize(runs, micros);
      final samples = <double>[];
      micros = 0;
      do {
        watch.reset();
        for (var i = 0; i < batch; ++i) {
          _blackhole = await run();
        }
        final elapsed = watch.elapsedMicroseconds;
        samples.add(elapsed / batch);
        micros += elapsed;
      } while (micros < durationMicros);

      _keepAlive();
      return Measurement.fromSamples(
        samples,
        rounds: samples.length * batch,
        size: size,
      );
    } finally {
      await teardown();
    }
  }
}

/// A placeholder that keeps a row in a comparison without measuring it, for
/// example when a library does not support one column's input. Its cell is
/// left empty and takes no part in the ranking.
class SkippedBenchmark extends Benchmark {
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
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) {
    throw UnsupportedError('$name is skipped${reason == null ? '' : ': '
        '$reason'}');
  }
}

class _FunctionSyncBenchmark extends SyncBenchmark {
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

class _FunctionAsyncBenchmark extends AsyncBenchmark {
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
  Future<void> setup() async {
    await _setup?.call();
  }

  @override
  Future<void> teardown() async {
    await _teardown?.call();
  }
}
