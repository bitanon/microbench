// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'benchmark.dart';
import 'engine.dart';
import 'options.dart';
import 'settings.dart';

/// The options the program was started with (`--quick`, `--full`,
/// `--samples`, `--warmup` and `--statistic`), or the standard ones.
MeasureOptions _options() =>
    RunSettings.current.options ?? MeasureOptions.standard;

/// A benchmark written for `package:benchmark_harness`, measured by
/// microbench: change the import to `package:microbench/harness.dart` and it
/// runs as before.
///
/// [measure] and [report] give the time of one [exercise] in microseconds,
/// as benchmark_harness does; [exercise] calls [run] 10 times unless
/// overridden. The number differs from benchmark_harness's: microbench warms
/// up until the time stops improving, then times many batches and reports
/// their trimmed mean (see `MeasureOptions`). An overridden [warmup] is not
/// called; the warmup runs [exercise].
///
/// The options the program was started with set how long it measures:
/// `--quick`, `--full`, `--samples`, `--warmup` and `--statistic`, in the
/// `MICROBENCH_ARGS` environment variable (which `dart run microbench` sets)
/// or the `microbench.args` define on the web. Nothing else of microbench
/// applies: no tables, `--save` or `--processes`. For those, extend
/// `SyncBenchmark` instead.
///
/// {@category Declaring}
class BenchmarkBase {
  /// Creates a benchmark labeled [name] whose [report] goes to [emitter].
  const BenchmarkBase(this.name, {this.emitter = const PrintEmitter()});

  /// The label [report] gives [emitter].
  final String name;

  /// Where [report] sends the score.
  final ScoreEmitter emitter;

  /// The code to measure. Not called when [exercise] is overridden without
  /// calling it.
  void run() {}

  /// Calls [run] once. benchmark_harness warms up with it; microbench does
  /// not call it, and warms up with [exercise].
  void warmup() {
    run();
  }

  /// The code [measure] times: [run] 10 times.
  void exercise() {
    for (var i = 0; i < 10; i++) {
      run();
    }
  }

  /// Untimed code that runs once before measuring.
  void setup() {}

  /// Untimed code that runs once after measuring, even if [exercise] throws.
  void teardown() {}

  /// Measures [f] the way [measure] measures [exercise], and returns its time
  /// in microseconds per call. [minimumMillis] is kept for compatibility and
  /// not used: the program's options set how long it measures.
  static double measureFor(void Function() f, int minimumMillis) =>
      measureSyncBenchmark(
        SyncBenchmark.from('measureFor', () {
          f();
          return null;
        }),
        _options(),
      ).runtimeMicros;

  /// Runs [setup], measures [exercise], runs [teardown], and returns the
  /// time of one [exercise] in microseconds.
  double measure() =>
      measureSyncBenchmark(_Exercise(this), _options()).runtimeMicros;

  /// Sends [measure]'s score to [emitter] under [name].
  void report() {
    emitter.emit(name, measure());
  }
}

/// [BenchmarkBase.exercise] as a benchmark the engine measures.
final class _Exercise extends SyncBenchmark {
  _Exercise(this._base) : super(_base.name);

  final BenchmarkBase _base;

  @override
  Object? run() {
    _base.exercise();
    return null;
  }

  @override
  void setup() => _base.setup();

  @override
  void teardown() => _base.teardown();
}

/// An asynchronous benchmark written for `package:benchmark_harness`,
/// measured by microbench: change the import to
/// `package:microbench/harness.dart` and it runs as before.
///
/// [measure] and [report] give the time of one [exercise] in microseconds;
/// [exercise] awaits [run] once unless overridden. Each [exercise] is
/// awaited before the next starts. As for [BenchmarkBase], an overridden
/// [warmup] is not called, and the options the program was started with set
/// how long it measures.
///
/// {@category Declaring}
class AsyncBenchmarkBase {
  /// Creates a benchmark labeled [name] whose [report] goes to [emitter].
  const AsyncBenchmarkBase(this.name, {this.emitter = const PrintEmitter()});

  /// The label [report] gives [emitter].
  final String name;

  /// Where [report] sends the score.
  final ScoreEmitter emitter;

  /// The code to measure. Not called when [exercise] is overridden without
  /// calling it.
  Future<void> run() async {}

  /// Awaits [run] once. benchmark_harness warms up with it; microbench does
  /// not call it, and warms up with [exercise].
  Future<void> warmup() async {
    await run();
  }

  /// The code [measure] times: [run] once.
  Future<void> exercise() async {
    await run();
  }

  /// Untimed code that runs once before measuring.
  Future<void> setup() async {}

  /// Untimed code that runs once after measuring, even if [exercise] throws.
  Future<void> teardown() async {}

  /// Measures [f] the way [measure] measures [exercise], and returns its time
  /// in microseconds per call. [minimumMillis] is kept for compatibility and
  /// not used: the program's options set how long it measures.
  static Future<double> measureFor(
    Future<void> Function() f,
    int minimumMillis,
  ) async {
    final benchmark = AsyncBenchmark.from('measureFor', () async {
      await f();
      return null;
    });
    final [result] = await measureAll([benchmark], options: _options());
    return result!.runtimeMicros;
  }

  /// Runs [setup], measures [exercise], runs [teardown], and returns the
  /// time of one [exercise] in microseconds.
  Future<double> measure() async {
    final [result] =
        await measureAll([_AsyncExercise(this)], options: _options());
    return result!.runtimeMicros;
  }

  /// Sends [measure]'s score to [emitter] under [name].
  Future<void> report() async {
    emitter.emit(name, await measure());
  }
}

/// [AsyncBenchmarkBase.exercise] as a benchmark the engine measures.
final class _AsyncExercise extends AsyncBenchmark {
  _AsyncExercise(this._base) : super(_base.name);

  final AsyncBenchmarkBase _base;

  @override
  Future<Object?> run() async {
    await _base.exercise();
    return null;
  }

  @override
  Future<void> setup() => _base.setup();

  @override
  Future<void> teardown() => _base.teardown();
}

/// Receives the scores that [BenchmarkBase.report] and
/// [AsyncBenchmarkBase.report] measure.
///
/// {@category Declaring}
// A class, not a function type, as in benchmark_harness, whose users extend
// and implement it.
// ignore: one_member_abstracts
abstract class ScoreEmitter {
  /// Creates an emitter for a subclass that handles benchmark scores.
  const ScoreEmitter();

  /// Receives the [value] measured for [testName], in microseconds.
  void emit(String testName, double value);
}

/// Prints each score as `Name(RunTime): 12.5 us.`.
///
/// {@category Declaring}
class PrintEmitter implements ScoreEmitter {
  /// Creates an emitter.
  const PrintEmitter();

  @override
  void emit(String testName, double value) {
    print('$testName(RunTime): $value us.');
  }
}

/// A [ScoreEmitter] that also receives the [emit] value's metric and unit,
/// as in `package:benchmark_harness`.
///
/// {@category Declaring}
abstract class ScoreEmitterV2 implements ScoreEmitter {
  /// Creates an emitter for a subclass that handles the score's metric and unit.
  ScoreEmitterV2();

  /// Receives the [value] measured for [testName], with the name of its
  /// [metric] and its [unit].
  @override
  void emit(
    String testName,
    double value, {
    String metric = 'RunTime',
    String unit,
  });
}

/// Prints each score as `Name(RunTime): 12.5`, followed by the unit when
/// one is given.
///
/// {@category Declaring}
class PrintEmitterV2 implements ScoreEmitterV2 {
  /// Creates an emitter.
  const PrintEmitterV2();

  @override
  void emit(
    String testName,
    double value, {
    String metric = 'RunTime',
    String unit = '',
  }) {
    print(['$testName($metric):', value, if (unit.isNotEmpty) unit].join(' '));
  }
}
