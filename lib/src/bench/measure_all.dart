part of 'bench.dart';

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
