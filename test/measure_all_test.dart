// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/bench/bench.dart' show growBatch;
import 'package:test/test.dart';

import 'utils.dart';

/// One batch of one run per sample, no warmup, two rounds.
const twoRounds = BenchmarkOptions(
  warmup: Duration.zero,
  duration: Duration.zero,
  batchTarget: Duration.zero,
  minBatch: 1,
  rounds: 2,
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
  _AsyncLogged(super.name, this.log);

  final List<String> log;

  @override
  Future<Object?> run() async {
    log.add(name);
    return 1;
  }
}

void main() {
  test('closes all sessions and preserves the first failure', () async {
    for (final failRun in [true, false]) {
      final log = <String>[];
      await expectLater(
          measureAll([
            _Logged('A', log, failTeardown: true, failOnRun: failRun ? 1 : -1),
            _Logged('B', log, failTeardown: true),
          ], options: twoRounds),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', failRun ? 'boom' : 'A')));
      expect(log.sublist(log.length - 2), ['A.teardown', 'B.teardown']);
    }
  });
  group('measureAll', () {
    test('alternates rounds in A B B A order', () async {
      final log = <String>[];
      final results = await measureAll(
        [_Logged('A', log), _AsyncLogged('B', log)],
        options: twoRounds,
      );
      expect(log, [
        'A.setup', 'A', // open A: setup, first run
        'B', // open B
        'A', 'B', // round 0
        'B', 'A', // round 1
        'A.teardown',
      ]);
      expect(results[0]!.samples, 2);
      expect(results[0]!.rounds, 2);
      expect(results[1]!.samples, 2);
    });

    test('a session past the duration sits out later rounds', () async {
      final log = <String>[];
      // One batch of a 20 ms run outlasts the 10 ms duration.
      final slow = SyncBenchmark.from('slow', () {
        final watch = Stopwatch()..start();
        while (watch.elapsedMilliseconds < 20) {}
        log.add('slow');
        return 1;
      });
      final results = await measureAll(
        [slow, _Logged('fast', log)],
        options: const BenchmarkOptions(
          warmup: Duration.zero,
          duration: Duration(milliseconds: 10),
          batchTarget: Duration.zero,
          minBatch: 1,
          rounds: 4,
        ),
      );
      expect(results[0]!.samples, 1); // round 0 only
      expect(results[1]!.samples, greaterThanOrEqualTo(4)); // every round
    });

    test('rounds below 1 count as 1', () async {
      final log = <String>[];
      await measureAll(
        [_Logged('A', log)],
        options: twoRounds.copyWith(rounds: 0),
      );
      expect(log, ['A.setup', 'A', 'A', 'A.teardown']);
    });

    test('a run slower than the batch target gets several samples', () async {
      // A 30 ms run under a 500 ms budget used to be forced into a batch of
      // minBatch runs, so the budget bought a single sample. Measured one
      // per batch, it yields many samples in the same time.
      final slow = SyncBenchmark.from('slow', () {
        final watch = Stopwatch()..start();
        while (watch.elapsedMilliseconds < 30) {}
        return 1;
      });
      final m = (await measureAll(
        [slow],
        options: const BenchmarkOptions(
          warmup: Duration(milliseconds: 5),
          duration: Duration(milliseconds: 500),
          minBatch: 10,
          rounds: 1,
        ),
      ))
          .single!;
      // One run per sample, not minBatch: the 500 ms budget buys ~16.
      expect(m.samples, greaterThan(8));
      expect(m.rounds, m.samples);
      expect(m.runtimeMicros, greaterThan(25000));
    });

    test('skipped and custom benchmarks', () async {
      final custom = FixedBenchmark('fixed', fixed(3));
      final results = await measureAll(
        [const SkippedBenchmark('s'), custom, _Logged('A', [])],
        options: twoRounds,
      );
      expect(results[0], isNull);
      expect(results[1], same(custom.result));
      expect(custom.lastOptions, same(twoRounds));
      expect(results[2], isNotNull);
    });

    test('verify passes on equal results', () async {
      final results = await measureAll(
        [
          _Logged('A', [], result: [1, 2]),
          _Logged('B', [], result: [1, 2]),
        ],
        options: twoRounds,
        verify: true,
      );
      expect(results, hasLength(2));
    });

    test('verify with only custom benchmarks does nothing', () async {
      final results = await measureAll(
        [FixedBenchmark('x', fixed(1))],
        verify: true,
      );
      expect(results.single, isNotNull);
    });

    test('verify throws on different results and tears down', () async {
      final log = <String>[];
      await expectLater(
        measureAll(
          [
            _Logged('A', log, result: 'x'),
            _Logged('B', log, result: 'y'),
          ],
          options: twoRounds,
          verify: true,
        ),
        throwsA(isA<OutputMismatchError>()
            .having((e) => e.baselineName, 'baselineName', 'A')
            .having((e) => e.expected, 'expected', 'x')
            .having((e) => e.name, 'name', 'B')
            .having((e) => e.actual, 'actual', 'y')
            .having((e) => e.toString(), 'toString',
                'OutputMismatchError: "B" returned y, but "A" returned x')),
      );
      expect(log, containsAll(['A.teardown', 'B.teardown']));
    });

    test('verify uses the given equality', () async {
      final results = await measureAll(
        [
          _Logged('A', [], result: 'x'),
          _Logged('B', [], result: 'X'),
        ],
        options: twoRounds,
        verify: true,
        equals: (a, b) => '$a'.toLowerCase() == '$b'.toLowerCase(),
      );
      expect(results, hasLength(2));
    });

    test('long results are shortened in the error', () {
      final e = OutputMismatchError('A', 'a' * 100, 'B', 'b');
      expect(e.toString(), contains('${'a' * 77}...'));
    });

    test('a failing run tears down every opened benchmark', () async {
      final log = <String>[];
      await expectLater(
        measureAll(
          [_Logged('A', log), _Logged('B', log, failOnRun: 0)],
          options: twoRounds,
        ),
        throwsStateError,
      );
      expect(log, containsAll(['A.teardown', 'B.teardown']));
    });
  });

  group('warmup', () {
    // A run far below the clock resolution used to read as 0 us per pair of
    // runs, so a 50 ms warmup of `() => 1` took about 25 s.
    const warm = BenchmarkOptions(
      warmup: Duration(milliseconds: 50),
      duration: Duration.zero,
      batchTarget: Duration.zero,
      minBatch: 1,
      rounds: 1,
    );

    test('a trivial sync run ends on time', () async {
      final watch = Stopwatch()..start();
      await measureAll([SyncBenchmark.from('one', () => 1)], options: warm);
      expect(watch.elapsedMilliseconds, lessThan(2000));
    });

    test('a trivial async run ends on time', () async {
      final watch = Stopwatch()..start();
      await measureAll([AsyncBenchmark.from('one', () async => 1)],
          options: warm);
      expect(watch.elapsedMilliseconds, lessThan(2000));
    });

    test('no warmup: a batch that times as 0 grows instead of spinning',
        () async {
      // A 10-run batch of a ~3 ns call reads as 0 us. Recording that zero
      // and looping until the budget ran out did millions of batches for a
      // 1 ms budget, and billions for the default one.
      final watch = Stopwatch()..start();
      final m = await measureAll(
        [SyncBenchmark.from('tiny', () => 1)],
        options: const BenchmarkOptions(
          warmup: Duration.zero,
          duration: Duration(milliseconds: 100),
          // Default minBatch (10) and batch target: the no-data path.
          rounds: 1,
        ),
      );
      expect(watch.elapsedMilliseconds, lessThan(3000));
      expect(m.single!.samples, greaterThan(1));
      expect(m.single!.runtimeMicros, greaterThanOrEqualTo(0));
    });

    test('an unmeasurable batch doubles until the cap, then stays there', () {
      expect(growBatch(10), 20);
      expect(growBatch(1 << 19), 1 << 20); // the last double is the cap
      expect(growBatch(1 << 20), 1 << 20); // and it never grows past it
    });

    test('warmup runs past the minimum while a run keeps speeding up',
        () async {
      // The run halves its time for the first few calls: a fixed warmup
      // would end there, leaving the samples to drift. Warmup must keep
      // going until the time stops improving.
      var calls = 0;
      final b = SyncBenchmark.from('speeds up', () {
        calls++;
        if (calls <= 4) {
          final watch = Stopwatch()..start();
          while (watch.elapsedMicroseconds < 2000) {}
        }
        return 1;
      });
      await measureAll(
        [b],
        options: const BenchmarkOptions(
          warmup: Duration(microseconds: 1),
          duration: Duration(milliseconds: 1),
          rounds: 1,
        ),
      );
      // At least the four slow calls, and enough quiet windows after them.
      expect(calls, greaterThan(20));
    });

    test('a run slower than a window still warms up promptly', () async {
      // 20 ms per call: a window fits several, and warmup ends well before
      // seconds, not one call per window for 20 windows.
      final slow = SyncBenchmark.from('slow', () {
        final watch = Stopwatch()..start();
        while (watch.elapsedMicroseconds < 20000) {}
        return 1;
      });
      final watch = Stopwatch()..start();
      await measureAll(
        [slow],
        options: const BenchmarkOptions(
          warmup: Duration(milliseconds: 1),
          duration: Duration(milliseconds: 50),
          rounds: 1,
        ),
      );
      expect(watch.elapsedMilliseconds, lessThan(2500));
    });
  });

  group('closure benchmarks', () {
    test('compare measures sync and async closures', () async {
      var syncRuns = 0, asyncRuns = 0;
      final table = await compare(
        'mixed',
        {
          'sync': () => ++syncRuns,
          'async': () async => ++asyncRuns,
        },
        options: twoRounds,
        out: StringBuffer(),
      );
      expect(syncRuns, greaterThan(1));
      expect(asyncRuns, greaterThan(1));
      final rows = table.groups.single.rows;
      expect(rows[0].cells.single!.samples, 2);
      expect(rows[1].cells.single!.samples, 2);
    });

    test('verify sees async results', () async {
      await expectLater(
        compare(
          'mismatch',
          {
            'a': () async => 1,
            'b': () async => 2,
          },
          options: twoRounds,
          verify: true,
          out: StringBuffer(),
        ),
        throwsA(isA<OutputMismatchError>()),
      );
    });
  });

  group('measureDiff', () {
    test('marks differences that are not significant', () async {
      // The representative time is the low end of the samples, 1 us here.
      final same = Measurement.fromSamples([1, 2, 3, 4, 5], size: 1000);
      final lines = <String>[];
      await FixedBenchmark('mine', same).measureDiff(
        [FixedBenchmark('other', same)],
        log: lines.add,
      );
      expect(lines.last, 'other: 8 Gbps [best] (≈ same)');
    });

    test('alpha sets what counts as the same', () async {
      // Identical samples give p = 1. A very strict alpha calls that
      // different, so the line shows a ratio instead of "≈ same".
      final same = Measurement.fromSamples([1, 2, 3, 4, 5], size: 1000);
      final lines = <String>[];
      await FixedBenchmark('mine', same).measureDiff(
        [FixedBenchmark('other', same)],
        alpha: 2,
        log: lines.add,
      );
      expect(lines.last, isNot(contains('≈ same')));
    });

    test('verify', () async {
      await expectLater(
        _Logged('A', [], result: 1).measureDiff(
          [_Logged('B', [], result: 2)],
          options: twoRounds,
          verify: true,
          log: (_) {},
        ),
        throwsA(isA<OutputMismatchError>()),
      );
    });
  });
}
