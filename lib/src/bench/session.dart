part of 'bench.dart';

/// Receives every benchmark result, so the compiler cannot treat the
/// benchmarked work as dead code and remove it. It is written on every run
/// and read once after measuring (see [_keepAlive]).
Object? _blackhole;

/// The largest batch the loop grows to when a whole batch times as zero.
/// A run this cheap is unmeasurable anyway; the bound keeps the loop from
/// spinning for the whole time budget.
const _maxBatch = 1 << 20;

/// Twice [batch], capped at [_maxBatch]. Used when a whole batch timed as
/// zero, so the next one is big enough to measure.
int growBatch(int batch) => batch * 2 < _maxBatch ? batch * 2 : _maxBatch;

/// Reads [_blackhole] through a comparison the compiler cannot fold away,
/// so every store to it must happen.
void _keepAlive() {
  if (identical(_blackhole, _keepAlive)) {
    print(_blackhole); // coverage:ignore-line
  }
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
    // One running watch: a run shorter than a clock tick would read as 0 if
    // the watch were reset for every run, and the warmup would never end.
    // The first run is timed too: for a run slower than the whole warmup it
    // is the only warmup run needed.
    final warmupMicros = options.warmup.inMicroseconds;
    final watch = Stopwatch()..start();
    result = b.run();
    _blackhole = result;
    var n = 1;
    var micros = warmupMicros == 0 ? 0 : watch.elapsedMicroseconds;
    while (micros < warmupMicros) {
      _blackhole = b.run();
      n++;
      micros = watch.elapsedMicroseconds;
      // Cheap runs are timed two at a time so the per-run rate is steady.
      if (micros < warmupMicros) {
        _blackhole = b.run();
        n++;
        micros = watch.elapsedMicroseconds;
      }
    }
    batch = options.batchSize(n, micros);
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
    // One running watch: a run shorter than a clock tick would read as 0 if
    // the watch were reset for every run, and the warmup would never end.
    // The first run is timed too: for a run slower than the whole warmup it
    // is the only warmup run needed.
    final warmupMicros = options.warmup.inMicroseconds;
    final watch = Stopwatch()..start();
    result = await b.run();
    var n = 1;
    var micros = warmupMicros == 0 ? 0 : watch.elapsedMicroseconds;
    while (micros < warmupMicros) {
      _blackhole = await b.run();
      n++;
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
