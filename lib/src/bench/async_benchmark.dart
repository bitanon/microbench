part of 'bench.dart';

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
