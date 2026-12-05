part of 'bench.dart';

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

/// The largest batch the loop grows to when a whole batch times as zero.
/// A run this cheap is unmeasurable anyway; the bound keeps the loop from
/// spinning for the whole time budget.
const _maxBatch = 1 << 20;

/// Twice [batch], capped at [_maxBatch]. Used when a whole batch timed as
/// zero, so the next one is big enough to measure.
int growBatch(int batch) => batch * 2 < _maxBatch ? batch * 2 : _maxBatch;

/// Microseconds in one warmup window for a cheap run.
const _windowMicros = 4000;

/// The fraction better than the best window that counts as progress during
/// warmup; smaller changes are clock noise.
const _improvement = 0.002;

/// Quiet windows in a row, after [BenchmarkOptions.warmup], that end the
/// warmup.
const _quietWindows = 4;

/// The most warmup may take when a run keeps speeding up.
const _maxWarmupMicros = 2000000;

/// What warmup learned: how many runs it made in how many microseconds,
/// from which the batch is sized (see [BenchmarkOptions.batchSize]).
class _Warmup {
  const _Warmup(this.runs, this.micros);

  /// Runs measured during warmup.
  final int runs;

  /// Microseconds those runs took, in total.
  final int micros;
}

/// The state of one warmup, shared by [_warmUpSync] and [_warmUpAsync],
/// which differ only in whether a run is awaited.
///
/// The JIT keeps optimizing a run while it is being measured: a benchmark
/// measured on an instance that has already run elsewhere, or right after
/// another benchmark in the same process, starts slower and speeds up. A
/// fixed warmup can end in the middle of that, and the samples then drift,
/// which is what makes two runs of the same benchmark disagree by more than
/// a percent. So warmup runs in windows and ends only once the per-call time
/// has stopped improving for [_quietWindows] windows, and at least
/// [BenchmarkOptions.warmup] has passed. A run slower than one window is
/// timed a few at a time and judged per call, so a slow benchmark does not
/// warm up for seconds.
class _Warming {
  _Warming(this.minMicros) : end = minMicros + _maxWarmupMicros;

  /// The warmup time asked for by the options.
  final int minMicros;

  /// When to stop regardless of progress.
  final int end;
  var best = double.infinity;
  var quiet = 0;
  var runs = 0;
  var micros = 0;
  var windows = 0;
  var first = true;

  /// How long the next window should be. The first window just times one
  /// run; after that, a window holds about four runs, so the per-call time
  /// can be compared from window to window even for a slow run.
  int get windowMicros {
    if (first) return 0;
    final fit = (best.isFinite ? best : 0.0) * 4;
    return fit > _windowMicros ? fit.ceil() : _windowMicros;
  }

  /// Records one finished window. Returns whether warmup is done.
  bool add(int start, int now, int calls) {
    if (first) {
      first = false;
      best = calls > 0 ? (now - start) / calls : double.infinity;
      runs += calls;
      micros += now - start;
      return false;
    }
    final perRun = calls == 0 ? 0.0 : (now - start) / calls;
    runs += calls;
    micros += now - start;
    windows++;
    if (perRun > 0 && perRun < best * (1 - _improvement)) {
      best = perRun;
      quiet = 0;
    } else {
      quiet++;
    }
    return now >= end || (quiet >= _quietWindows && now >= minMicros);
  }

  _Warmup result() => _Warmup(runs, micros < 1 ? 1 : micros);
}

/// Runs the synchronous [run] in windows until the per-call time stops
/// improving, then returns how many runs it made and how long they took.
_Warmup _warmUpSync(
  Object? Function() run,
  int Function() elapsed,
  int minMicros,
) {
  final w = _Warming(minMicros);
  while (true) {
    final start = elapsed();
    var calls = 0;
    final window = w.windowMicros;
    if (window == 0) {
      _blackhole = run();
      calls = 1;
    } else {
      while (elapsed() - start < window) {
        _blackhole = run();
        calls++;
      }
    }
    if (w.add(start, elapsed(), calls)) break;
  }
  return w.result();
}

/// [_warmUpSync] for an asynchronous benchmark; each call is awaited.
Future<_Warmup> _warmUpAsync(
  Future<Object?> Function() run,
  int Function() elapsed,
  int minMicros,
) async {
  final w = _Warming(minMicros);
  while (true) {
    final start = elapsed();
    var calls = 0;
    final window = w.windowMicros;
    if (window == 0) {
      _blackhole = await run();
      calls = 1;
    } else {
      while (elapsed() - start < window) {
        _blackhole = await run();
        calls++;
      }
    }
    if (w.add(start, elapsed(), calls)) break;
  }
  return w.result();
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
    final minMicros = options.warmup.inMicroseconds;
    if (minMicros <= 0) {
      // No warmup asked for: the batch is the whole measurement.
      batch = options.batchSize(0, 0);
      return;
    }
    final watch = Stopwatch()..start();
    final warmup =
        _warmUpSync(b.run, () => watch.elapsedMicroseconds, minMicros);
    batch = options.batchSize(warmup.runs, warmup.micros);
  }

  void sampleSync(int micros) {
    final b = _b;
    var n = batch;
    final watch = Stopwatch()..start();
    var total = 0;
    do {
      watch.reset();
      for (var i = 0; i < n; ++i) {
        _blackhole = b.run();
      }
      final elapsed = watch.elapsedMicroseconds;
      if (elapsed == 0 && micros > 0 && n < _maxBatch) {
        // The whole batch fit inside one clock tick, so it timed nothing.
        // When a budget is still to fill, grow the batch until it can be
        // timed instead of recording a zero and spinning for the rest of
        // the budget. With no budget, the batch is the whole measurement.
        n = growBatch(n);
        continue;
      }
      samples.add(elapsed / n);
      runs += n;
      total += elapsed;
      if (elapsed == 0) break; // unmeasurable even at the cap
    } while (total < micros);
    batch = n;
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
    final minMicros = options.warmup.inMicroseconds;
    if (minMicros <= 0) {
      // No warmup asked for: the batch is the whole measurement.
      batch = options.batchSize(0, 0);
      return;
    }
    final watch = Stopwatch()..start();
    final warmup =
        await _warmUpAsync(b.run, () => watch.elapsedMicroseconds, minMicros);
    batch = options.batchSize(warmup.runs, warmup.micros);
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
