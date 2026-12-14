// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'package:microbench/harness.dart';
import 'package:microbench/microbench.dart' show MeasureOptions, RunSettings;
import 'package:test/test.dart';

import 'fixtures/harness_template.dart' as template;
import 'utils.dart' show single, singleRuns, spin, tiny;

/// What [body] prints, one entry per line, measured with [options].
Future<List<String>> printed(
  FutureOr<void> Function() body, [
  MeasureOptions options = single,
]) async {
  final lines = <String>[];
  await runZoned(
    () => RunSettings(options: options).apply(() async => body()),
    zoneSpecification: ZoneSpecification(
      print: (_, __, ___, line) => lines.add(line),
    ),
  );
  return lines;
}

/// A score [PrintEmitter] prints: `1.5`, `2.0e-7` and the like.
final _score = r'[0-9.]+(e-?[0-9]+)?';

/// Records each call, and each score it emits.
class _Log extends ScoreEmitter {
  final calls = <String>[];

  @override
  void emit(String testName, double value) =>
      calls.add('emit $testName ${value >= 0}');
}

class _MetricLog extends ScoreEmitterV2 {
  final calls = <(String, double, String, String)>[];

  @override
  void emit(String testName, double value,
          {String metric = 'RunTime', String unit = ''}) =>
      calls.add((testName, value, metric, unit));
}

class _Counted extends BenchmarkBase {
  _Counted(this.log, {this.fail = false}) : super('counted', emitter: log);

  final _Log log;
  final bool fail;

  @override
  void run() {
    spin(2);
    log.calls.add('run');
    if (fail) throw StateError('run');
  }

  @override
  void setup() => log.calls.add('setup');

  @override
  void teardown() => log.calls.add('teardown');
}

/// Overrides [exercise] to run once, and [warmup] to fail.
class _Once extends _Counted {
  _Once(super.log);

  @override
  void exercise() => run();

  @override
  void warmup() => throw StateError('warmup');
}

class _AsyncCounted extends AsyncBenchmarkBase {
  _AsyncCounted(this.log, {this.fail = false})
      : super('async counted', emitter: log);

  final _Log log;
  final bool fail;

  @override
  Future<void> run() async {
    spin(2);
    log.calls.add('run');
    if (fail) throw StateError('run');
  }

  @override
  Future<void> setup() async => log.calls.add('setup');

  @override
  Future<void> teardown() async => log.calls.add('teardown');
}

/// Overrides [exercise] to run twice, and [warmup] to fail.
class _AsyncTwice extends _AsyncCounted {
  _AsyncTwice(super.log);

  @override
  Future<void> exercise() async {
    await run();
    await run();
  }

  @override
  Future<void> warmup() => throw StateError('warmup');
}

void main() {
  test("benchmark_harness's template runs with its import swapped", () async {
    expect(await printed(template.main, tiny), [
      matches(RegExp('^Template\\(RunTime\\): $_score us\\.\$')),
    ]);
  });

  group('BenchmarkBase', () {
    test(
        'times exercise, which runs run 10 times, between setup and '
        'teardown', () async {
      final log = _Log();
      late double score;
      await printed(() => score = _Counted(log).measure());
      expect(score, greaterThanOrEqualTo(0));
      expect(log.calls, [
        'setup',
        for (var i = 0; i < 10 * singleRuns; i++) 'run',
        'teardown',
      ]);
    });

    test('times an overridden exercise, and never calls warmup', () async {
      final log = _Log();
      await printed(() => _Once(log).measure());
      expect(log.calls,
          ['setup', for (var i = 0; i < singleRuns; i++) 'run', 'teardown']);
    });

    test('tears down when run throws', () async {
      final log = _Log();
      await expectLater(
          printed(() => _Counted(log, fail: true).measure()), throwsStateError);
      expect(log.calls, ['setup', 'run', 'teardown']);
    });

    test('report sends the score to the emitter under the name', () async {
      final log = _Log();
      await printed(() => _Counted(log).report());
      expect(log.calls.last, 'emit counted true');
    });

    test('warmup runs run once', () {
      final log = _Log();
      _Counted(log).warmup();
      expect(log.calls, ['run']);
    });

    test('by default, measures an empty run and prints the score', () async {
      expect(const BenchmarkBase('empty').emitter, isA<PrintEmitter>());
      expect(await printed(() => const BenchmarkBase('empty').report()), [
        matches(RegExp('^empty\\(RunTime\\): $_score us\\.\$')),
      ]);
    });

    test('measureFor measures f, whatever the minimum', () async {
      var calls = 0;
      late double score;
      await printed(() =>
          score = BenchmarkBase.measureFor(() => spin(2) + calls++, 1000000));
      expect(score, greaterThanOrEqualTo(0));
      expect(calls, singleRuns);
    });
  });

  group('AsyncBenchmarkBase', () {
    test(
        'times exercise, which awaits run once, between setup and '
        'teardown', () async {
      final log = _Log();
      late double score;
      await printed(() async => score = await _AsyncCounted(log).measure());
      expect(score, greaterThanOrEqualTo(0));
      expect(log.calls,
          ['setup', for (var i = 0; i < singleRuns; i++) 'run', 'teardown']);
    });

    test('times an overridden exercise, and never calls warmup', () async {
      final log = _Log();
      await printed(() => _AsyncTwice(log).measure());
      expect(log.calls, [
        'setup',
        for (var i = 0; i < 2 * singleRuns; i++) 'run',
        'teardown',
      ]);
    });

    test('tears down when run throws', () async {
      final log = _Log();
      await expectLater(printed(() => _AsyncCounted(log, fail: true).measure()),
          throwsStateError);
      expect(log.calls, ['setup', 'run', 'teardown']);
    });

    test('report sends the score to the emitter under the name', () async {
      final log = _Log();
      await printed(() => _AsyncCounted(log).report());
      expect(log.calls.last, 'emit async counted true');
    });

    test('warmup awaits run once', () async {
      final log = _Log();
      await _AsyncCounted(log).warmup();
      expect(log.calls, ['run']);
    });

    test('by default, measures an empty run and prints the score', () async {
      expect(const AsyncBenchmarkBase('empty').emitter, isA<PrintEmitter>());
      expect(await printed(() => const AsyncBenchmarkBase('empty').report()), [
        matches(RegExp('^empty\\(RunTime\\): $_score us\\.\$')),
      ]);
    });

    test('measureFor measures f, whatever the minimum', () async {
      var calls = 0;
      late double score;
      await printed(() async => score = await AsyncBenchmarkBase.measureFor(
          () async => spin(2) + calls++, 1000000));
      expect(score, greaterThanOrEqualTo(0));
      expect(calls, singleRuns);
    });
  });

  group('emitters', () {
    test('PrintEmitter prints the score in microseconds', () async {
      expect(await printed(() => const PrintEmitter().emit('n', 1.5)),
          ['n(RunTime): 1.5 us.']);
    });

    test('PrintEmitterV2 prints the metric, and the unit when given', () async {
      expect(
          await printed(() {
            const PrintEmitterV2()
              ..emit('n', 1.5)
              ..emit('n', 2.5, metric: 'Speed', unit: 'MB/s');
          }),
          ['n(RunTime): 1.5', 'n(Speed): 2.5 MB/s']);
    });

    test('a ScoreEmitterV2 is a ScoreEmitter', () {
      expect(const PrintEmitterV2(), isA<ScoreEmitterV2>());
      expect(const PrintEmitterV2(), isA<ScoreEmitter>());
    });

    test('a ScoreEmitterV2 subclass receives the metric and unit', () {
      final log = _MetricLog();
      log.emit('n', 2.5, metric: 'Speed', unit: 'MB/s');
      expect(log.calls, [('n', 2.5, 'Speed', 'MB/s')]);
    });
  });
}
