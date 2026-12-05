part of 'bench.dart';

/// How many samples are recorded between convergence checks.
const _checkEvery = 10;

/// Quiet checks in a row that end the exercise phase once
/// [BenchmarkOptions.minSamples] are recorded. One quiet check is too few:
/// the 10th percentile moves as the sample count grows, so a single check can
/// read as settled and then fall again.
const _quietChecks = 3;

/// Whether a [elapsed]-microsecond batch of [runs] runs timed nothing and
/// should grow before recording: true when the whole batch fit inside one
/// clock tick while there is still a time budget to fill. The web's clock is
/// a whole millisecond, so a cheap run reaches this; on the VM only the sync
/// loop does.
bool _tooFast(int elapsed, int runs, int micros) =>
    elapsed == 0 && micros > 0 && runs < _maxBatch;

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

  /// The low end at the last check; [double.infinity] before any.
  var _lastLow = double.infinity;

  /// Samples recorded at the last check.
  var _lastCheck = 0;

  /// Consecutive checks in which the low end did not improve.
  var _quiet = 0;

  /// Whether the low end has stopped moving, so
  /// [BenchmarkOptions.duration] need not be spent in full. It settles within
  /// a few dozen batches, well before the time budget: this is what makes a
  /// run finish early without changing the answer.
  bool get settled => _quiet >= _quietChecks;

  Future<void> open();
  Future<void> sample(int micros);
  Future<void> close();

  /// The batch size to start with, from [warmup], or the minimum when no
  /// warmup was asked for and there is no data to size it.
  int batchFor(_Warmup? warmup) => warmup == null
      ? options.batchSize(0, 0)
      : options.batchSize(warmup.runs, warmup.micros);

  /// Records one timed batch of [elapsed] microseconds over [calls] runs,
  /// and returns whether the loop should stop: a batch that timed nothing at
  /// the cap is unmeasurable, and a settled low end needs no more samples.
  bool addBatch(int elapsed, int calls) {
    samples.add(elapsed / calls);
    runs += calls;
    if (samples.length - _lastCheck >= _checkEvery &&
        samples.length >= options.minSamples) {
      final low = lowEndMicros(List<double>.of(samples)..sort());
      if (low > _lastLow * (1 - _noise)) {
        _quiet++;
      } else {
        _quiet = 0;
        _lastLow = low;
      }
      _lastCheck = samples.length;
    }
    return settled || elapsed == 0;
  }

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
      batch = batchFor(null);
      return;
    }
    final watch = Stopwatch()..start();
    batch = batchFor(
        _warmUpSync(b.run, () => watch.elapsedMicroseconds, minMicros));
  }

  void sampleSync(int micros) {
    if (settled) return;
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
      if (_tooFast(elapsed, n, micros)) {
        n = growBatch(n);
        continue;
      }
      total += elapsed;
      if (addBatch(elapsed, n)) break;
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
      batch = batchFor(null);
      return;
    }
    final watch = Stopwatch()..start();
    batch = batchFor(
        await _warmUpAsync(b.run, () => watch.elapsedMicroseconds, minMicros));
  }

  @override
  Future<void> sample(int micros) async {
    if (settled) return;
    final b = _b;
    var n = batch;
    final watch = Stopwatch()..start();
    var total = 0;
    do {
      watch.reset();
      for (var i = 0; i < n; ++i) {
        _blackhole = await b.run();
      }
      final elapsed = watch.elapsedMicroseconds;
      // On the web a whole batch can fit in one millisecond tick; an awaited
      // run always crosses a tick on the VM, so only node reaches this.
      if (_tooFast(elapsed, n, micros)) {
        n = growBatch(n); // coverage:ignore-line
        continue; // coverage:ignore-line
      }
      total += elapsed;
      if (addBatch(elapsed, n)) break;
    } while (total < micros);
    batch = n;
  }

  @override
  Future<void> close() async {
    if (!opened) return;
    _keepAlive();
    await _b.teardown();
  }
}
