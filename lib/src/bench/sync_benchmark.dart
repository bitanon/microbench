part of 'bench.dart';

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
