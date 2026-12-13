import 'package:microbench/harness.dart';
import 'package:microbench/microbench.dart' show RunSettings;

import 'common.dart';

/// Records each score, with its metric and unit when given.
class _Scores implements ScoreEmitterV2 {
  final lines = <String>[];

  @override
  void emit(
    String testName,
    double value, {
    String metric = 'RunTime',
    String unit = 'us',
  }) =>
      lines.add('$testName $metric $unit ${value > 0}');
}

/// A benchmark as written for benchmark_harness: [run] sums [data], which
/// [setup] builds and [teardown] drops; [exercise] calls [run] 10 times.
class _Sum extends BenchmarkBase {
  _Sum(ScoreEmitter emitter) : super('sum', emitter: emitter);

  List<int> data = const [];
  final calls = <String>[];
  int total = 0;

  @override
  void setup() {
    calls.add('setup');
    data = List.generate(size, (i) => i);
  }

  @override
  void run() {
    for (final x in data) {
      total += x;
    }
  }

  @override
  void warmup() => calls.add('warmup');

  @override
  void teardown() {
    calls.add('teardown');
    data = const [];
  }
}

/// [run] awaits a microtask; [exercise] awaits it twice.
class _Twice extends AsyncBenchmarkBase {
  _Twice(ScoreEmitter emitter) : super('twice', emitter: emitter);

  int runs = 0;

  @override
  Future<void> run() async {
    await Future<void>.value();
    runs++;
  }

  @override
  Future<void> exercise() async {
    await run();
    await run();
  }

  @override
  Future<void> setup() async {}

  @override
  Future<void> teardown() async {}

  @override
  Future<void> warmup() async => throw StateError('never called');
}

/// `package:microbench/harness.dart`: benchmarks written for
/// `package:benchmark_harness` run unchanged but for their import, and
/// honour the options the program was started with.
Future<void> harness() async {
  section('benchmark_harness drop-in');
  await RunSettings(options: opts).apply(() async {
    final scores = _Scores();
    final sum = _Sum(scores);
    check('BenchmarkBase.name and emitter', [sum.name, sum.emitter == scores],
        ['sum', true]);
    final micros = sum.measure();
    checkThat(
        'BenchmarkBase.measure: microseconds per exercise', micros > 0, micros);
    // An overridden warmup is never called; setup and teardown run once.
    check('BenchmarkBase setup, warmup, teardown', sum.calls,
        ['setup', 'teardown']);
    checkThat('BenchmarkBase.exercise ran run', sum.total > 0, sum.total);
    sum.report();

    final twice = _Twice(scores);
    final asyncMicros = await twice.measure();
    checkThat('AsyncBenchmarkBase.measure', asyncMicros > 0, asyncMicros);
    checkThat('AsyncBenchmarkBase.exercise ran run twice per call',
        twice.runs.isEven && twice.runs > 0, twice.runs);
    await twice.report();
    check('ScoreEmitterV2.emit receives each report', scores.lines,
        ['sum RunTime us true', 'twice RunTime us true']);

    // The defaults: an empty run, exercised 10 times (once when async), and
    // a warmup that calls run.
    const empty = BenchmarkBase('empty');
    empty.warmup();
    empty.exercise();
    checkThat('BenchmarkBase defaults', empty.measure() >= 0);
    const asyncEmpty = AsyncBenchmarkBase('async empty');
    await asyncEmpty.warmup();
    await asyncEmpty.exercise();
    checkThat('AsyncBenchmarkBase defaults', await asyncEmpty.measure() >= 0);

    // measureFor times a function; its minimum is kept for compatibility.
    var calls = 0;
    final each = BenchmarkBase.measureFor(() => calls++, 2000);
    checkThat('BenchmarkBase.measureFor', each >= 0 && calls > 0, calls);
    final eachAsync =
        await AsyncBenchmarkBase.measureFor(() async => calls++, 2000);
    checkThat('AsyncBenchmarkBase.measureFor', eachAsync >= 0, eachAsync);

    // The default emitter prints `Name(RunTime): X us.`; PrintEmitterV2
    // names the metric, and adds the unit when given.
    check('BenchmarkBase default emitter', empty.emitter is PrintEmitter, true);
    const PrintEmitter().emit('PrintEmitter', 1.5);
    const PrintEmitterV2().emit('PrintEmitterV2', 1.5, metric: 'Speed');
  });
}
