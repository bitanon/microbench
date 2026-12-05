part of 'bench.dart';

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
