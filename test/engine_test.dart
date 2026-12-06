// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The timing engine's contract. Only these tests measure for real; they
// assert counts, order and bounds, never speeds.

import 'dart:async';

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/engine.dart' show engineClockKey;
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/observer.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// One-run batches, no warmup, one sample in each of two rounds.
const twoRounds = BenchmarkOptions(
  warmup: Duration.zero,
  batchTarget: Duration.zero,
  samples: 2,
  rounds: 2,
  duration: Duration.zero,
);

class _Logged extends SyncBenchmark {
  _Logged(super.name, this.log,
      {this.result = 1, this.failOnRun = -1, this.failTeardown = false});

  final List<String> log;
  final Object? result;
  final int failOnRun;
  final bool failTeardown;
  int runs = 0;

  @override
  Object? run() {
    if (runs++ == failOnRun) throw StateError('boom');
    _spin(2); // longer than any clock tick, so no batch times as zero
    log.add(name);
    return result;
  }

  @override
  void setup() => log.add('$name.setup');

  @override
  void teardown() {
    log.add('$name.teardown');
    if (failTeardown) throw StateError(name);
  }
}

class _AsyncLogged extends AsyncBenchmark {
  _AsyncLogged(super.name, this.log, {this.fail = false});

  final List<String> log;
  final bool fail;

  @override
  Future<Object?> run() async {
    if (fail) throw StateError('boom');
    _spin(2);
    log.add(name);
    return 1;
  }

  @override
  Future<void> setup() async => log.add('$name.setup');

  @override
  Future<void> teardown() async => log.add('$name.teardown');
}

class _Plain extends SyncBenchmark {
  const _Plain() : super('plain');

  @override
  Object? run() => null;
}

class _PlainAsync extends AsyncBenchmark {
  const _PlainAsync() : super('plain');

  @override
  Future<Object?> run() async => null;
}

/// Writes every event to [events].
class _Recorder implements RunObserver {
  _Recorder(this.events);

  final List<String> events;

  @override
  void cellsStarting(
          String? title, String group, String column, List<String> names) =>
      events.add('cells $group $column $names');

  @override
  void measuring(List<String> names) => events.add('measuring $names');

  @override
  void opening(int index) => events.add('opening $index');

  @override
  void warming(int index, double perRunMicros, double bestMicros) =>
      events.add('warming $index');

  @override
  void warmed(int index, double micros) => events.add('warmed $index');

  @override
  void round(int round, int rounds, int perRound, bool reversed) =>
      events.add('round $round/$rounds x$perRound $reversed');

  @override
  void sample(int index, double perRunMicros) => events.add('sample $index');

  @override
  void finished(int index) => events.add('finished $index');

  @override
  void cellDone(String row) => events.add('done $row');
}

/// Busy-waits [micros] microseconds and returns 1.
int _spin(int micros) {
  final watch = Stopwatch()..start();
  while (watch.elapsedMicroseconds < micros) {}
  return 1;
}

void main() {
  group('phases', () {
    test('setup, first runs, warmup, then rounds in A B, B A order', () async {
      final log = <String>[];
      await measureAll([_Logged('A', log), _Logged('B', log)],
          options: twoRounds);
      expect(log, [
        'A.setup', 'A', // open A: setup and the first run
        'B.setup', 'B', // open B
        'A', 'B', // one warmup batch each (calibration only)
        'A', 'A', // round 1: A's settling batch, then its sample
        'B', 'B', // round 1: B's settling batch, then its sample
        'B', 'A', // round 2, reversed
        'A.teardown', 'B.teardown',
      ]);
    });

    test('a run observer hears every phase, between batches', () async {
      final events = <String>[];
      await runZoned(
        () => measureAll([_Logged('A', []), _Logged('B', [])],
            options: twoRounds),
        zoneValues: {runObserverKey: _Recorder(events)},
      );
      expect(events, [
        'measuring [A, B]', 'opening 0', 'opening 1', //
        'warming 0', 'warmed 0', 'warming 1', 'warmed 1',
        'round 0/2 x1 false', 'sample 0', 'sample 1',
        'round 1/2 x1 true', 'sample 1', 'finished 1', 'sample 0', //
        'finished 0',
      ]);

      events.clear();
      runZoned(
        () => _Logged('S', []).measureSync(twoRounds),
        zoneValues: {runObserverKey: _Recorder(events)},
      );
      expect(events, [
        'measuring [S]', 'opening 0', 'warming 0', 'warmed 0', //
        'round 0/2 x1 false', 'sample 0', 'round 1/2 x1 false', 'sample 0',
        'finished 0',
      ]);
    });

    test('async benchmarks follow the same phases', () async {
      final log = <String>[];
      await measureAll([_AsyncLogged('A', log), _Logged('B', log)],
          options: twoRounds);
      expect(log, [
        'A.setup', 'A', 'B.setup', 'B', //
        'A', 'B', 'A', 'A', 'B', 'B', 'B', 'A', //
        'A.teardown', 'B.teardown',
      ]);
    });

    test('verify runs before any warmup', () async {
      final log = <String>[];
      await expectLater(
        measureAll(
          [_Logged('A', log, result: 1), _Logged('B', log, result: 2)],
          options: twoRounds,
          verify: true,
        ),
        throwsA(isA<OutputMismatchError>()),
      );
      expect(log, [
        'A.setup', 'A', 'B.setup', 'B', //
        'A.teardown', 'B.teardown',
      ]);
    });

    test('verify uses the given equality', () async {
      final results = await measureAll(
        [_Logged('A', [], result: 1), _Logged('B', [], result: 2)],
        options: twoRounds,
        verify: true,
        equals: (a, b) => true,
      );
      expect(results, hasLength(2));
    });

    test('verify with nothing to compare does nothing', () async {
      final r = await measureAll([FixedBenchmark('x', fixed(1))],
          options: single, verify: true);
      expect(r.single!.runtimeMicros, 1);
    });
  });

  group('samples', () {
    test('exactly the requested samples, one run each', () {
      final m = SyncBenchmark.from('one', () => 1).measureSync(
          const BenchmarkOptions(
              warmup: Duration.zero,
              batchTarget: Duration.zero,
              samples: 7,
              rounds: 3));
      // 7 samples over 3 rounds round up to 3 per round. A batch that a
      // coarse clock times as zero doubles instead of counting, so there may
      // be more runs than samples.
      expect(m.samples, 9);
      expect(m.runs, greaterThanOrEqualTo(9));
    });

    test('a batch a coarse clock times as zero grows instead', () async {
      final m = await runZoned(
        () => SyncBenchmark.from('one', () => 1).measure(const BenchmarkOptions(
            warmup: Duration.zero,
            batchTarget: Duration.zero,
            samples: 3,
            rounds: 1)),
        zoneValues: {engineClockKey: _CoarseClock.new},
      );
      expect(m.samples, 3);
      // Only batches long enough to read 1 ms became samples.
      expect(m.runs, greaterThan(3));
      expect(m.runtimeMicros, greaterThan(0));
    });

    test('rounds and samples below 1 count as 1', () {
      final m = SyncBenchmark.from('one', () => 1).measureSync(
          const BenchmarkOptions(
              warmup: Duration.zero,
              batchTarget: Duration.zero,
              samples: 0,
              rounds: 0));
      expect(m.samples, 1);
    });

    test('batches fill the batch target', () {
      final m = SyncBenchmark.from('cheap', () => 1).measureSync(tiny);
      expect(m.samples, tiny.samples);
      // Many runs per 1 ms batch.
      expect(m.runs / m.samples, greaterThan(10));
    });

    test('a run slower than the duration gets one sample per round', () {
      final m = SyncBenchmark.from('slow', () => _spin(3000)).measureSync(
          const BenchmarkOptions(
              warmup: Duration.zero,
              batchTarget: Duration(milliseconds: 1),
              samples: 40,
              rounds: 2,
              duration: Duration(milliseconds: 4)));
      expect(m.samples, 2);
      expect(m.runs, 2);
    });

    test('slow benchmarks do not multiply each other\'s rounds', () async {
      final watch = Stopwatch()..start();
      await measureAll([
        SyncBenchmark.from('a', () => _spin(2000)),
        SyncBenchmark.from('b', () => _spin(2000)),
      ],
          options: const BenchmarkOptions(
              warmup: Duration.zero,
              batchTarget: Duration(milliseconds: 1),
              samples: 1000,
              rounds: 4,
              duration: Duration(milliseconds: 20)));
      // 2 x (20 ms + 4 rounds of at most one 2 ms overshoot) + setup.
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('warmup', () {
    test('a trivial run ends promptly', () async {
      const warm = BenchmarkOptions(
          warmup: Duration(milliseconds: 50), samples: 1, rounds: 1);
      final watch = Stopwatch()..start();
      await measureAll([SyncBenchmark.from('one', () => 1)], options: warm);
      await measureAll([AsyncBenchmark.from('one', () async => 1)],
          options: warm);
      expect(watch.elapsedMilliseconds, lessThan(5000));
    });

    test('runs past the minimum while a run keeps speeding up', () {
      // The first calls are slow, as on a cold JIT: a fixed warmup would
      // stop there and the samples would drift.
      var calls = 0;
      SyncBenchmark.from('speeds up', () {
        if (++calls <= 4) _spin(2000);
        return 1;
      }).measureSync(const BenchmarkOptions(
          warmup: Duration(microseconds: 1),
          batchTarget: Duration(milliseconds: 1),
          samples: 1,
          rounds: 1));
      expect(calls, greaterThan(20));
    });

    test('a run slower than the batch target warms up in a few calls', () {
      var calls = 0;
      SyncBenchmark.from('slow', () {
        calls++;
        return _spin(5000);
      }).measureSync(const BenchmarkOptions(
          warmup: Duration(milliseconds: 1),
          batchTarget: Duration(milliseconds: 1),
          samples: 1,
          rounds: 1));
      // First run, five warmup calls, a settling batch and a sample.
      expect(calls, lessThan(12));
    });

    test('a first run longer than the longest warmup is the warmup', () async {
      // Every batch times as 3 s, past the 2 s the warmup may take: no
      // warmup batch and no settling batch, only the first run and a
      // sample per round.
      final events = <String>[];
      var calls = 0;
      int count() => ++calls;
      const options =
          BenchmarkOptions(warmup: Duration.zero, samples: 3, rounds: 3);
      final m = await runZoned(
        () => measureAll([
          SyncBenchmark.from('sync', count),
          AsyncBenchmark.from('async', () async => count()),
          ClosureBenchmark('closure', count),
          ClosureBenchmark('closure async', () async => count()),
        ], options: options),
        zoneValues: {
          engineClockKey: _SecondsClock.new,
          runObserverKey: _Recorder(events),
        },
      );
      expect(calls, 4 * (1 + 3));
      for (final r in m) {
        expect(r!.samples, 3);
        expect(r.runtimeMicros, 3e6);
      }
      expect(events.where((e) => e.startsWith('warming')), isEmpty);
      expect(events.where((e) => e.startsWith('warmed')), hasLength(4));

      calls = 0;
      final one = runZoned(
        () => SyncBenchmark.from('sync', count).measureSync(options),
        zoneValues: {engineClockKey: _SecondsClock.new},
      );
      expect(calls, 1 + 3);
      expect(one.samples, 3);
    });

    test('a first run shorter than that still warms up', () async {
      // Each batch times as 1 s: under the 2 s limit, so warmup runs.
      var calls = 0;
      await runZoned(
        () => measureAll([SyncBenchmark.from('sync', () => ++calls)],
            options: const BenchmarkOptions(
                warmup: Duration.zero, samples: 1, rounds: 1)),
        zoneValues: {engineClockKey: () => _SecondsClock(1)},
      );
      // The first run, warmup until past 2 s, a settling batch, a sample.
      expect(calls, greaterThan(1 + 1));
    });

    test('gives up after two seconds past the minimum', () {
      // Every call is slower than the last, so the time never settles...
      // but improving is what extends warmup, so make it keep improving.
      var cost = 3000;
      final watch = Stopwatch()..start();
      SyncBenchmark.from('ever faster', () {
        if (cost > 200) cost -= 30;
        return _spin(cost);
      }).measureSync(const BenchmarkOptions(
          warmup: Duration.zero,
          batchTarget: Duration(microseconds: 100),
          samples: 1,
          rounds: 1));
      expect(watch.elapsedMilliseconds, lessThan(4000));
    });
  });

  group('failures', () {
    test('tear down every opened benchmark and keep the first failure',
        () async {
      for (final failRun in [true, false]) {
        final log = <String>[];
        await expectLater(
          measureAll([
            _Logged('A', log, failTeardown: true),
            _Logged('B', log, failOnRun: failRun ? 2 : -1),
          ], options: twoRounds),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', failRun ? 'boom' : 'A')),
        );
        expect(log, containsAllInOrder(['A.teardown', 'B.teardown']));
      }
    });

    test('a failing setup closes only what was opened', () async {
      final log = <String>[];
      final failing = SyncBenchmark.from('B', () => 1,
          setup: () => throw StateError('setup'));
      await expectLater(
          measureAll([_Logged('A', log), failing], options: twoRounds),
          throwsStateError);
      expect(log, ['A.setup', 'A', 'A.teardown']);
    });

    test('sync and async run failures tear down', () async {
      var down = 0;
      expect(
        () => SyncBenchmark.from('s', () => throw StateError('x'),
            teardown: () => down++).measureSync(single),
        throwsStateError,
      );
      final log = <String>[];
      await expectLater(
          _AsyncLogged('a', log, fail: true).measure(single), throwsStateError);
      expect(down, 1);
      expect(log, ['a.setup', 'a.teardown']);
    });
  });

  group('benchmark kinds', () {
    test('sync and async classes with default hooks', () async {
      expect(const _Plain().measureSync(single).samples, 1);
      expect((await const _Plain().measure(single)).samples, 1);
      expect((await const _PlainAsync().measure(single)).samples, 1);
    });

    test('from wraps closures and hooks', () async {
      var runs = 0, setups = 0, teardowns = 0;
      final s = SyncBenchmark.from('fn', () => _spin(2) + ++runs,
          size: 3, setup: () => setups++, teardown: () => teardowns++);
      expect(s.measureSync(single).size, 3);
      expect([runs, setups, teardowns], [singleRuns, 1, 1]);

      runs = setups = teardowns = 0;
      final a = AsyncBenchmark.from('fn', () async => _spin(2) + ++runs,
          size: 3,
          setup: () async => setups++,
          teardown: () async => teardowns++);
      expect((await a.measure(single)).size, 3);
      expect([runs, setups, teardowns], [singleRuns, 1, 1]);
      expect(AsyncBenchmark.from('x', () async => 1).size, 0);
    });

    test('closures are measured as sync or async by their first result',
        () async {
      var syncRuns = 0, asyncRuns = 0;
      final table = await compare(
        'mixed',
        {
          'sync': () => _spin(2) + ++syncRuns,
          'async': () async => _spin(2) + ++asyncRuns,
        },
        options: twoRounds,
        out: StringBuffer(),
      );
      expect([syncRuns, asyncRuns], [5, 5]);
      for (final row in table.groups.single.rows) {
        expect(row.cells.single!.samples, 2);
      }
    });

    test('a closure async only on its first run is measured as async',
        () async {
      var i = 0;
      await compare(
          'sometimes async', {'x': () => i++ == 0 ? Future.value(1) : _spin(2)},
          options: twoRounds, out: StringBuffer());
      expect(i, 5);
    });

    test('skipped and custom benchmarks', () async {
      final custom = FixedBenchmark('custom', fixed(3));
      final r = await measureAll(
        [const SkippedBenchmark('s'), custom, SyncBenchmark.from('x', () => 1)],
        options: single,
      );
      expect(r[0], isNull);
      expect(r[1], same(custom.result));
      expect(custom.lastOptions, same(single));
      expect(r[2]!.samples, 1);
    });
  });
}

/// A clock on which every timed batch takes [seconds] seconds.
class _SecondsClock implements Stopwatch {
  _SecondsClock([this.seconds = 3]);

  final int seconds;

  @override
  int get frequency => 1;
  @override
  int get elapsedTicks => seconds;
  @override
  int get elapsedMilliseconds => seconds * 1000;
  @override
  int get elapsedMicroseconds => seconds * 1000000;
  @override
  Duration get elapsed => Duration(seconds: seconds);
  @override
  bool get isRunning => true;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void reset() {}
}

/// A clock that ticks once per millisecond, like some browsers'.
class _CoarseClock implements Stopwatch {
  final _real = Stopwatch();

  @override
  int get frequency => 1000;
  @override
  int get elapsedTicks => _real.elapsedMicroseconds ~/ 1000;
  @override
  int get elapsedMilliseconds => elapsedTicks;
  @override
  int get elapsedMicroseconds => elapsedTicks * 1000;
  @override
  Duration get elapsed => Duration(milliseconds: elapsedTicks);
  @override
  bool get isRunning => _real.isRunning;
  @override
  void start() => _real.start();
  @override
  void stop() => _real.stop();
  @override
  void reset() => _real.reset();
}
