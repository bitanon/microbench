// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// The timing engine: everything that decides what a [Measurement] says.
///
/// A benchmark goes through three phases (see `guides/how-it-works.md`):
///
/// 1. **Open**: setup, then one run whose result `verify` compares.
/// 2. **Warmup**: batches of runs, doubling until one fills a batch window,
///    then repeated until the per-run time stops improving. The benchmarks
///    of one comparison take turns, one batch each. The fastest per-run
///    time seen sizes the measured batches.
/// 3. **Rounds**: [MeasureOptions.samples] timed batches, split into
///    [MeasureOptions.rounds] rounds that visit the benchmarks of one
///    comparison in A B, B A order.
///
/// Every benchmark is timed by one of three loops, in warmup and in
/// measuring alike: [_timeClosure] for a closure (from `benchmark` or
/// [SyncBenchmark.from]), [_timeSync] for another [SyncBenchmark], and
/// [_timeAsync] for the rest. Their calls are made megamorphic first (see
/// [_padCallSites]), so the JIT calls every benchmark the same way.
library;

import 'dart:async';

import 'benchmark.dart';
import 'deep_equals.dart';
import 'measurement.dart';
import 'observer.dart';
import 'options.dart';

/// Receives every result, so the compiler cannot treat the benchmarked work
/// as dead code and remove it. Written on every run, read by [_keepAlive].
Object? _blackhole;

/// Keeps [value] alive: the compiler cannot remove the work that computed
/// it, as it could remove work whose result nothing uses.
///
/// Returning the result from `run` does the same once per run, and stays
/// the first choice. Call [consume] for results that `run` cannot return,
/// such as each element a loop produces:
///
/// ```dart
/// benchmark('forEach', () => list.forEach(consume));
/// ```
///
/// Each call costs a store to a static field. A `double`, or an `int` too
/// large for a small integer, is boxed first: on the VM, that allocates on
/// every call.
///
/// {@category Declaring}
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
@pragma('wasm:prefer-inline')
void consume(Object? value) {
  _blackhole = value;
}

/// Reads [_blackhole] through a test the compiler cannot fold away, so every
/// store to it must happen.
void _keepAlive() {
  if (identical(_blackhole, _keepAlive)) {
    print(_blackhole); // coverage:ignore-line
  }
}

/// How much a per-run time must improve, as a fraction, to count as the JIT
/// still speeding the code up rather than clock noise.
const _noise = 0.002;

/// Warmup windows in a row without improvement that end the warmup. A
/// cheap run whose first calls are slow, as on a cold JIT, looks like a slow
/// run until it speeds up, so even a window of one call needs this many.
const _quietWindows = 4;

/// The longest warmup may run past [MeasureOptions.warmup] while a run
/// keeps speeding up, in microseconds.
const _maxExtraWarmup = 2000000;

/// The largest batch. A run so cheap that this many still time as zero is
/// unmeasurable; the cap only keeps the loop from spinning forever.
const _maxBatch = 1 << 30;

/// A zone value of type `Stopwatch Function()` that replaces the clock of
/// the benchmarks measured in the zone. Tests use it to simulate a clock as
/// coarse as some browsers' (1 ms), which the VM's never is.
const engineClockKey = #microbench.engineClock;

/// Never measured: timed once each before any benchmark, they give the
/// calls in [_timeSync], [_timeClosure] and [_timeAsync] more targets than
/// the JIT inlines for. Otherwise the JIT inlines one benchmark of a
/// comparison into the loop and calls the others, which made identical
/// benchmarks differ by 15-20% depending on their order. Megamorphic, every
/// benchmark is called alike, as in AOT code.
const _syncPads = <SyncBenchmark>[_S0(), _S1(), _S2(), _S3(), _S4()];
const _asyncPads = <AsyncBenchmark>[_A0(), _A1(), _A2(), _A3(), _A4()];

/// Times every sync pad once, as a class and as a closure (see
/// [_syncPads]).
void _padSyncSites(Stopwatch watch) {
  for (final p in _syncPads) {
    _timeSync(p, 1, watch);
    _timeClosure(p.run, 1, watch);
  }
}

/// [_padSyncSites], and the same for [_timeAsync].
Future<void> _padCallSites(Stopwatch watch) async {
  _padSyncSites(watch);
  for (final p in _asyncPads) {
    await _timeAsync(p, 1, watch);
    await _timeAsync(AsyncBenchmark.from('', p.run), 1, watch);
  }
}

final class _S0 extends SyncBenchmark {
  const _S0() : super('');
  @override
  Object? run() => 0;
}

final class _S1 extends SyncBenchmark {
  const _S1() : super('');
  @override
  Object? run() => 1;
}

final class _S2 extends SyncBenchmark {
  const _S2() : super('');
  @override
  Object? run() => 2;
}

final class _S3 extends SyncBenchmark {
  const _S3() : super('');
  @override
  Object? run() => 3;
}

final class _S4 extends SyncBenchmark {
  const _S4() : super('');
  @override
  Object? run() => 4;
}

final class _A0 extends AsyncBenchmark {
  const _A0() : super('');
  @override
  Future<Object?> run() async => 0;
}

final class _A1 extends AsyncBenchmark {
  const _A1() : super('');
  @override
  Future<Object?> run() async => 1;
}

final class _A2 extends AsyncBenchmark {
  const _A2() : super('');
  @override
  Future<Object?> run() async => 2;
}

final class _A3 extends AsyncBenchmark {
  const _A3() : super('');
  @override
  Future<Object?> run() async => 3;
}

final class _A4 extends AsyncBenchmark {
  const _A4() : super('');
  @override
  Future<Object?> run() async => 4;
}

/// Times [n] runs of [b] on [watch], in ticks.
///
/// One compiled loop for every batch: AOT otherwise inlined it into some
/// callers, so warmup sized the batches with one copy and the rounds timed
/// them with another. Its loop starts on an aligned address, so where the
/// rest of the program lands cannot change the time it adds to a run: out
/// of line and unaligned, an empty run took 1.54 ns instead of 1.36.
@pragma('vm:never-inline')
@pragma('vm:align-loops')
int _timeSync(SyncBenchmark b, int n, Stopwatch watch) {
  watch.reset();
  for (var i = 0; i < n; i++) {
    _blackhole = b.run();
  }
  return watch.elapsedTicks;
}

/// Times [n] runs of the closure [run] on [watch], in ticks: one call a
/// run, where [_timeSync] over a [SyncBenchmark] that calls it makes two.
/// Kept out of line and aligned, like [_timeSync].
@pragma('vm:never-inline')
@pragma('vm:align-loops')
int _timeClosure(Object? Function() run, int n, Stopwatch watch) {
  watch.reset();
  for (var i = 0; i < n; i++) {
    _blackhole = run();
  }
  return watch.elapsedTicks;
}

/// Times [n] awaited runs of [b] on [watch], in ticks.
Future<int> _timeAsync(AsyncBenchmark b, int n, Stopwatch watch) async {
  watch.reset();
  for (var i = 0; i < n; i++) {
    _blackhole = await b.run();
  }
  return watch.elapsedTicks;
}

/// One benchmark being measured: opened once, warmed up, then sampled over
/// any number of rounds, and closed.
class _Session {
  _Session(this.benchmark, this.options, this.index, this.observer);

  final Benchmark benchmark;
  final MeasureOptions options;

  /// This benchmark's position, for [observer].
  final int index;

  /// Told what happens, between batches; `null` when nobody listens.
  final RunObserver? observer;
  final Stopwatch _watch = switch (Zone.current[engineClockKey]) {
    Stopwatch Function() clock => clock(),
    _ => Stopwatch(),
  }
    ..start();
  late final double _microsPerTick = 1e6 / _watch.frequency;

  /// What is timed: a sync benchmark's closure, if it has one, else the
  /// [SyncBenchmark]; or the [AsyncBenchmark]. A closure benchmark's is
  /// known once its first run returns.
  Object? Function()? _closure;
  SyncBenchmark? _sync;
  AsyncBenchmark? _async;

  var _opened = false;

  /// The result of the first run, for `verify`.
  Object? result;

  final _samples = <double>[];
  final _roundSizes = <int>[];
  var _runs = 0;

  // Warmup.
  var _warming = true;
  var _batch = 1;
  var _best = double.infinity;
  var _quiet = 0;
  var _warmMicros = 0.0;

  // The current round.
  var _discard = true;
  var _roundLeft = 0;
  var _roundTaken = 0;
  var _roundBudget = 0.0;
  var _roundSpent = 0.0;

  /// Runs setup and the first run.
  Future<void> open() async {
    switch (benchmark) {
      case SyncBenchmark():
        openSync();
      case AsyncBenchmark b:
        await b.setup();
        _opened = true;
        _async = b;
        _watch.reset();
        result = await b.run();
        _firstRun(_watch.elapsedTicks);
      case ClosureBenchmark(:final name, :final run, :final setup):
        await setup?.call();
        _opened = true;
        _watch.reset();
        switch (run()) {
          case Future<Object?> first:
            result = await first;
            _firstRun(_watch.elapsedTicks);
            // Not `async`, which would add a future to every timed run.
            _async = AsyncBenchmark.from(
              name,
              () => switch (run()) {
                Future<Object?> f => f,
                final r => Future.value(r),
              },
            );
          case final first:
            _firstRun(_watch.elapsedTicks);
            result = first;
            _closure = run;
        }
    }
    _blackhole = result;
  }

  /// [open] for a [SyncBenchmark].
  void openSync() {
    final b = benchmark as SyncBenchmark;
    b.setup();
    _opened = true;
    _sync = b;
    _closure = closureOf(b);
    _watch.reset();
    result = b.run();
    _firstRun(_watch.elapsedTicks);
    _blackhole = result;
  }

  /// After the first run, which took [ticks]: a run longer than the longest
  /// warmup is warm after one, and recompiling is a negligible part of it,
  /// so that run is its warmup and no batch after it is discarded. A run of
  /// 40 s otherwise took two more runs before the first sample.
  void _firstRun(int ticks) {
    final micros = ticks * _microsPerTick;
    if (micros < options.warmup.inMicroseconds + _maxExtraWarmup) return;
    _best = micros;
    _warmMicros = micros;
    _warming = false;
    _discard = false;
    observer?.warmed(index, micros);
  }

  /// Runs teardown, if [open] got past setup.
  Future<void> close() async {
    if (!_opened) return;
    _keepAlive();
    switch (benchmark) {
      case SyncBenchmark b:
        b.teardown();
      case AsyncBenchmark b:
        await b.teardown();
      case ClosureBenchmark(:final teardown):
        await teardown?.call();
    }
  }

  /// [close] for a [SyncBenchmark].
  void closeSync() {
    if (!_opened) return;
    _keepAlive();
    (benchmark as SyncBenchmark).teardown();
  }

  /// Runs batches until the current phase (warmup, or a round) is over.
  Future<void> drive() async {
    final a = _async;
    if (a == null) {
      driveSync();
      return;
    }
    for (var n = _next; n > 0; n = _next) {
      _record(n, await _timeAsync(a, n, _watch));
    }
  }

  /// Times one batch of the current phase; false once the phase is over.
  Future<bool> step() async {
    final n = _next;
    if (n <= 0) return false;
    final a = _async;
    _record(n, a == null ? _timeBatch(n) : await _timeAsync(a, n, _watch));
    return true;
  }

  /// [drive] for a sync benchmark.
  void driveSync() {
    for (var n = _next; n > 0; n = _next) {
      _record(n, _timeBatch(n));
    }
  }

  /// Times [n] runs of a sync benchmark: its closure, if it has one.
  int _timeBatch(int n) => switch (_closure) {
        final run? => _timeClosure(run, n, _watch),
        _ => _timeSync(_sync!, n, _watch),
      };

  /// About how long [rounds] rounds of up to [perRound] batches, each
  /// stopping once [budget] is spent, will take once warmed up: batches of
  /// the size and per-run time warmup settled on, plus the batch discarded
  /// first. 0 when warmup timed nothing.
  double plannedMicros(int rounds, int perRound, double budget) {
    final batch = _batch * _best;
    if (!batch.isFinite || batch <= 0) return 0;
    final byBudget = (budget / batch).ceil();
    final perRoundBatches = perRound < byBudget ? perRound : byBudget;
    return (rounds * (perRoundBatches < 1 ? 1 : perRoundBatches) +
            (_discard ? 1 : 0)) *
        batch;
  }

  /// Starts a round that records up to [batches] samples, and stops early
  /// once [micros] have been spent and at least one sample is recorded.
  void startRound(int batches, double micros) {
    _roundSizes.add(0);
    _roundLeft = batches;
    _roundTaken = 0;
    _roundBudget = micros;
    _roundSpent = 0;
  }

  /// The batch to time next, or 0 when the phase is over.
  int get _next {
    if (_warming) return _batch;
    if (_roundTaken >= _roundLeft) return 0;
    if (_roundTaken > 0 && _roundSpent >= _roundBudget) return 0;
    return _batch;
  }

  void _record(int n, int ticks) {
    final micros = ticks * _microsPerTick;
    if (_warming) {
      _warm(n, micros);
      return;
    }
    _roundSpent += micros;
    if (micros <= 0 && n < _maxBatch) {
      // A coarse clock (1 ms on some browsers) timed the whole batch as zero:
      // grow it instead of recording an impossible sample.
      _batch = n * 2;
      return;
    }
    if (_discard) {
      // The first batch after every benchmark has warmed up settles any code
      // the later warmups recompiled; it is not a sample.
      _discard = false;
      return;
    }
    _samples.add(micros / n);
    _roundSizes.last++;
    _runs += n;
    _roundTaken++;
    observer?.sample(index, micros / n);
  }

  void _warm(int n, double micros) {
    _warmMicros += micros;
    final window = options.batchTarget.inMicroseconds;
    if (micros < window && n < _maxBatch) {
      // Calibrating: too short to time well or to judge, so double it. The
      // clock is read once per batch, never per run, so its own cost does
      // not inflate the per-run time.
      _batch = n * 2;
    } else {
      final perRun = micros / n;
      if (perRun < _best * (1 - _noise)) {
        _best = perRun;
        _quiet = 0;
      } else {
        _quiet++;
      }
      _batch = _batchFor(window);
      observer?.warming(index, perRun, _best);
    }
    final min = options.warmup.inMicroseconds;
    final calibrated = _best.isFinite;
    if ((calibrated &&
            (min <= 0 || (_quiet >= _quietWindows && _warmMicros >= min))) ||
        _warmMicros >= min + _maxExtraWarmup) {
      _warming = false;
      observer?.warmed(index, _warmMicros);
    }
  }

  /// Runs that fill [window] microseconds at the best per-run time.
  int _batchFor(int window) {
    if (window <= 0 || _best <= 0) return 1;
    final fit = (window / _best).ceil();
    return fit < 1 ? 1 : (fit > _maxBatch ? _maxBatch : fit);
  }

  Measurement measurement() => Measurement.fromSamples(
        _samples,
        roundSizes: [
          for (final n in _roundSizes)
            if (n > 0) n,
        ],
        runs: _runs,
        size: benchmark.size,
        statistic: options.statistic,
      );
}

/// How [MeasureOptions.samples] and [MeasureOptions.duration] split
/// into rounds: the samples each benchmark records per round, and the
/// microseconds it may spend on them.
({int rounds, int perRound, double budget}) _schedule(
  MeasureOptions options,
) {
  final rounds = options.rounds < 1 ? 1 : options.rounds;
  final samples = options.samples < 1 ? 1 : options.samples;
  return (
    rounds: rounds,
    perRound: (samples / rounds).ceil(),
    budget: options.duration.inMicroseconds / rounds,
  );
}

/// Measures [benchmarks] together and returns their results in order, with
/// `null` for each [SkippedBenchmark].
///
/// Every benchmark is set up and run once first (and checked, if [verify]
/// is set), then warmed up, then measured in `options.rounds` rounds visited
/// in A B C, C B A, ... order, so slow drift such as CPU heating affects all
/// of them alike. A [Benchmark] that only overrides [Benchmark.measure] is
/// measured afterwards in one go.
///
/// Parameters:
/// - [benchmarks]: the benchmarks to measure.
/// - [options]: timing parameters for each benchmark.
/// - [verify]: check, before measuring, that every benchmark's first result
///   equals the first benchmark's, using [equals].
/// - [equals]: the equality for [verify]; [deepEquals] by default.
///
/// Throws:
/// - [ResultMismatchError] if [verify] is set and results differ.
Future<List<Measurement?>> measureAll(
  List<Benchmark> benchmarks, {
  MeasureOptions options = MeasureOptions.standard,
  bool verify = false,
  bool Function(Object? a, Object? b) equals = deepEquals,
}) async {
  if (Zone.current[plannedRowsZoneKey] != null) throw const CountingStopped();
  final observer = currentRunObserver();
  observer?.measuring([for (final b in benchmarks) b.name]);
  final sessions = [
    for (var i = 0; i < benchmarks.length; i++)
      switch (benchmarks[i]) {
        final b &&
              (SyncBenchmark() || AsyncBenchmark() || ClosureBenchmark()) =>
          _Session(b, options, i, observer),
        _ => null,
      },
  ];
  final open = <_Session>[];
  Object? failure;
  StackTrace? trace;
  try {
    for (final s in sessions) {
      if (s == null) continue;
      open.add(s);
      observer?.opening(s.index);
      await s.open();
    }
    if (verify) _verify(open, equals);
    await _padCallSites(Stopwatch()..start());
    // Warm up in turns, one batch each, so the JIT sees every benchmark of
    // the comparison equally often before it optimizes the timing loop.
    for (var warming = true; warming;) {
      warming = false;
      for (final s in open) {
        if (await s.step()) warming = true;
      }
    }
    final (:rounds, :perRound, :budget) = _schedule(options);
    if (observer != null) {
      var planned = 0.0;
      for (final s in open) {
        planned += s.plannedMicros(rounds, perRound, budget);
      }
      observer.planned(planned);
    }
    for (var r = 0; r < rounds; r++) {
      observer?.round(r, rounds, perRound, r.isOdd);
      for (final s in r.isEven ? open : open.reversed) {
        s.startRound(perRound, budget);
        await s.drive();
        if (r == rounds - 1) observer?.finished(s.index);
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
  if (failure != null) Error.throwWithStackTrace(failure, trace!);
  return [
    for (var i = 0; i < benchmarks.length; i++)
      switch ((sessions[i], benchmarks[i])) {
        (final s?, _) => s.measurement(),
        (_, SkippedBenchmark()) => null,
        (_, final b) => await b.measure(options),
      },
  ];
}

void _verify(List<_Session> open, bool Function(Object?, Object?) equals) {
  if (open.isEmpty) return;
  final first = open.first;
  for (final s in open.skip(1)) {
    if (!equals(first.result, s.result)) {
      throw ResultMismatchError(
        first.benchmark.name,
        first.result,
        s.benchmark.name,
        s.result,
      );
    }
  }
}

/// Measures [benchmark] synchronously: [measureAll] for one sync benchmark.
Measurement measureSyncBenchmark(
  SyncBenchmark benchmark,
  MeasureOptions options,
) {
  if (Zone.current[plannedRowsZoneKey] != null) throw const CountingStopped();
  final observer = currentRunObserver();
  observer?.measuring([benchmark.name]);
  final s = _Session(benchmark, options, 0, observer);
  try {
    observer?.opening(0);
    s.openSync();
    _padSyncSites(s._watch);
    s.driveSync();
    final (:rounds, :perRound, :budget) = _schedule(options);
    observer?.planned(s.plannedMicros(rounds, perRound, budget));
    for (var r = 0; r < rounds; r++) {
      observer?.round(r, rounds, perRound, false);
      s.startRound(perRound, budget);
      s.driveSync();
    }
    observer?.finished(0);
  } finally {
    s.closeSync();
  }
  return s.measurement();
}
