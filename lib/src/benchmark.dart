// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'options.dart';
import 'stats.dart';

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

  /// Measures this benchmark together with [others] (see [measureAll]), and
  /// logs one line per benchmark comparing it with this one.
  ///
  /// The best result is marked `[best]`. Each of [others] shows how many
  /// times faster or slower it is than this benchmark, or `≈ same` when the
  /// difference is not significant.
  ///
  /// Parameters:
  /// - [others]: the benchmarks to compare with this one.
  /// - [options]: timing parameters.
  /// - [metric]: what to compare, throughput by default.
  /// - [verify]: first check that all benchmarks return equal results.
  /// - [log]: where the lines go, [print] by default.
  ///
  /// Throws:
  /// - [OutputMismatchError] if [verify] is set and results differ.
  Future<List<Measurement>> measureDiff(
    List<Benchmark> others, {
    BenchmarkOptions options = BenchmarkOptions.standard,
    Metric metric = Metric.throughput,
    bool verify = false,
    void Function(String line) log = print,
  }) async {
    final all = [this, ...others];
    final results = [
      for (final m in await measureAll(all, options: options, verify: verify))
        m!,
    ];
    final scores = [for (final r in results) metric.score(r)];
    var best = scores.first;
    for (final s in scores) {
      if (s > best) best = s;
    }
    for (var i = 0; i < all.length; i++) {
      var line = '${all[i].name}: ${metric.format(results[i])}';
      if (scores[i] == best) line += ' [best]';
      if (i > 0) {
        final p = mannWhitneyP(
          results.first.sampleMicros,
          results[i].sampleMicros,
        );
        line += p != null && p >= 0.05
            ? ' (≈ same)'
            : ratioText(scores[i], scores.first, ' (', ')');
      }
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

/// Thrown when benchmarks that should compute the same thing return
/// different results (see the `verify` option of [measureAll]).
class OutputMismatchError extends Error {
  /// Creates an error for [name] returning [actual] where [baselineName]
  /// returned [expected].
  OutputMismatchError(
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
  String toString() => 'OutputMismatchError: "$name" returned '
      '${_preview(actual)}, but "$baselineName" returned '
      '${_preview(expected)}';
}

String _preview(Object? value) {
  final text = '$value';
  return text.length <= 80 ? text : '${text.substring(0, 77)}...';
}

/// Measures [benchmarks] together and returns their results in order, with
/// `null` for each [SkippedBenchmark].
///
/// Every benchmark is set up and warmed up first. Then each one's measuring
/// time is split into `options.rounds` rounds, visited in A B C, C B A, ...
/// order, so slow drift such as CPU heating affects all of them alike.
/// Benchmarks that only override [Benchmark.measure] are measured afterwards
/// in one go.
///
/// Parameters:
/// - [benchmarks]: the benchmarks to measure.
/// - [options]: timing parameters for each benchmark.
/// - [verify]: check, before measuring, that every benchmark's first result
///   equals the first benchmark's, using [equals].
/// - [equals]: the equality for [verify]; [deepEquals] by default.
///
/// Throws:
/// - [OutputMismatchError] if [verify] is set and results differ.
Future<List<Measurement?>> measureAll(
  List<Benchmark> benchmarks, {
  BenchmarkOptions options = BenchmarkOptions.standard,
  bool verify = false,
  bool Function(Object? a, Object? b) equals = deepEquals,
}) async {
  final sessions = [for (final b in benchmarks) _session(b, options)];
  final results = List<Measurement?>.filled(benchmarks.length, null);
  final open = <_Session>[];
  Object? failure;
  StackTrace? trace;
  try {
    for (final s in sessions) {
      if (s == null) continue;
      open.add(s);
      await s.open();
    }
    if (verify && open.isNotEmpty) {
      final first = open.first;
      for (final s in open.skip(1)) {
        if (!equals(first.result, s.result)) {
          throw OutputMismatchError(
            first.benchmark.name,
            first.result,
            s.benchmark.name,
            s.result,
          );
        }
      }
    }
    final rounds = options.rounds < 1 ? 1 : options.rounds;
    final duration = options.duration.inMicroseconds;
    final micros = duration ~/ rounds;
    // A session whose batches outlast the whole duration (a run of seconds)
    // sits out the remaining rounds, so rounds do not multiply its cost.
    final spent = <_Session, int>{for (final s in open) s: 0};
    final watch = Stopwatch()..start();
    for (var r = 0; r < rounds; r++) {
      final order = r.isEven ? open : open.reversed;
      for (final s in order) {
        if (r > 0 && duration > 0 && spent[s]! >= duration) continue;
        watch.reset();
        await s.sample(micros);
        spent[s] = spent[s]! + watch.elapsedMicroseconds;
      }
    }
  } catch (error, stack) {
    failure = error;
    trace = stack;
  } finally {
    for (final s in open) {
      try {
        await s.close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
  }
  if (failure != null) {
    Error.throwWithStackTrace(failure, trace!);
  }
  for (var i = 0; i < benchmarks.length; i++) {
    final b = benchmarks[i];
    final s = sessions[i];
    if (s != null) {
      results[i] = s.measurement();
    } else if (b is! SkippedBenchmark) {
      results[i] = await b.measure(options);
    }
  }
  return results;
}

_Session? _session(Benchmark b, BenchmarkOptions options) {
  if (b is SyncBenchmark) return _SyncSession(b, options);
  if (b is AsyncBenchmark) return _AsyncSession(b, options);
  if (b is _ClosureBenchmark) return _ClosureSession(b, options);
  return null;
}

/// One benchmark being measured: set up and warmed up once by [open], then
/// sampled any number of times, then torn down by [close].
abstract class _Session {
  _Session(this.benchmark, this.options);

  final Benchmark benchmark;
  final BenchmarkOptions options;
  final samples = <double>[];
  var runs = 0;
  var batch = 1;
  var opened = false;

  /// The result of the first run.
  Object? result;

  Future<void> open();
  Future<void> sample(int micros);
  Future<void> close();

  Measurement measurement() => Measurement.fromSamples(
        samples,
        rounds: runs,
        size: benchmark.size,
      );
}

class _SyncSession extends _Session {
  _SyncSession(SyncBenchmark super.benchmark, super.options);

  SyncBenchmark get _b => benchmark as SyncBenchmark;

  @override
  Future<void> open() async => openSync();

  @override
  Future<void> sample(int micros) async => sampleSync(micros);

  @override
  Future<void> close() async => closeSync();

  void openSync() {
    final b = _b;
    b.setup();
    opened = true;
    result = b.run();
    _blackhole = result;
    // One running watch: a run shorter than a clock tick would read as 0 if
    // the watch were reset for every run, and the warmup would never end.
    final warmupMicros = options.warmup.inMicroseconds;
    final watch = Stopwatch()..start();
    var n = 0;
    var micros = 0;
    while (micros < warmupMicros) {
      _blackhole = b.run();
      _blackhole = b.run();
      n += 2;
      micros = watch.elapsedMicroseconds;
    }
    batch = options.batchSize(n, micros);
  }

  void sampleSync(int micros) {
    final b = _b;
    final n = batch;
    final watch = Stopwatch()..start();
    var total = 0;
    do {
      watch.reset();
      for (var i = 0; i < n; ++i) {
        _blackhole = b.run();
      }
      final elapsed = watch.elapsedMicroseconds;
      samples.add(elapsed / n);
      runs += n;
      total += elapsed;
    } while (total < micros);
  }

  void closeSync() {
    if (!opened) return;
    _keepAlive();
    _b.teardown();
  }
}

class _AsyncSession extends _Session {
  _AsyncSession(AsyncBenchmark super.benchmark, super.options);

  AsyncBenchmark get _b => benchmark as AsyncBenchmark;

  @override
  Future<void> open() async {
    final b = _b;
    await b.setup();
    opened = true;
    result = await b.run();
    _blackhole = result;
    // One running watch: a run shorter than a clock tick would read as 0 if
    // the watch were reset for every run, and the warmup would never end.
    final warmupMicros = options.warmup.inMicroseconds;
    final watch = Stopwatch()..start();
    var n = 0;
    var micros = 0;
    while (micros < warmupMicros) {
      _blackhole = await b.run();
      _blackhole = await b.run();
      n += 2;
      micros = watch.elapsedMicroseconds;
    }
    batch = options.batchSize(n, micros);
  }

  @override
  Future<void> sample(int micros) async {
    final b = _b;
    final n = batch;
    final watch = Stopwatch()..start();
    var total = 0;
    do {
      watch.reset();
      for (var i = 0; i < n; ++i) {
        _blackhole = await b.run();
      }
      final elapsed = watch.elapsedMicroseconds;
      samples.add(elapsed / n);
      runs += n;
      total += elapsed;
    } while (total < micros);
  }

  @override
  Future<void> close() async {
    if (!opened) return;
    _keepAlive();
    await _b.teardown();
  }
}

/// Measures a [_ClosureBenchmark] as sync or async, decided by whether its
/// first run returns a [Future].
class _ClosureSession extends _Session {
  _ClosureSession(_ClosureBenchmark super.benchmark, super.options);

  late _Session _inner;

  @override
  Future<void> open() async {
    final b = benchmark as _ClosureBenchmark;
    await b.setup?.call();
    opened = true;
    final first = b.run();
    if (first is Future<Object?>) {
      await first;
      Future<Object?> next() {
        final r = b.run();
        return r is Future<Object?> ? r : Future.value(r);
      }

      _inner = _AsyncSession(
        AsyncBenchmark.from(b.name, next, size: b.size),
        options,
      );
    } else {
      _inner = _SyncSession(
          SyncBenchmark.from(b.name, b.run, size: b.size), options);
    }
    await _inner.open();
    result = _inner.result;
  }

  @override
  Future<void> sample(int micros) => _inner.sample(micros);

  @override
  Future<void> close() async {
    if (!opened) return;
    await _inner.close();
    await (benchmark as _ClosureBenchmark).teardown?.call();
  }

  @override
  Measurement measurement() => _inner.measurement();
}

/// A benchmark over a closure that may return a [Future]; it is measured as
/// async if its first run does. Create one with [closureBenchmark].
class _ClosureBenchmark extends Benchmark {
  _ClosureBenchmark(
    String name,
    this.run, {
    int size = 0,
    this.setup,
    this.teardown,
  }) : super(name, size);

  final FutureOr<Object?> Function() run;
  final FutureOr<void> Function()? setup;
  final FutureOr<void> Function()? teardown;

  @override
  Future<Measurement> measure([
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) async {
    return (await measureAll([this], options: options)).first!;
  }
}

/// A benchmark over [run], measured as async when [run] returns a [Future]
/// and as sync otherwise, with optional unmeasured [setup] and [teardown].
Benchmark closureBenchmark(
  String name,
  FutureOr<Object?> Function() run, {
  int size = 0,
  FutureOr<void> Function()? setup,
  FutureOr<void> Function()? teardown,
}) {
  return _ClosureBenchmark(
    name,
    run,
    size: size,
    setup: setup,
    teardown: teardown,
  );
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
    final s = _SyncSession(this, options);
    try {
      s.openSync();
      s.sampleSync(options.duration.inMicroseconds);
    } finally {
      s.closeSync();
    }
    return s.measurement();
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
    final s = _AsyncSession(this, options);
    try {
      await s.open();
      await s.sample(options.duration.inMicroseconds);
    } finally {
      await s.close();
    }
    return s.measurement();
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
