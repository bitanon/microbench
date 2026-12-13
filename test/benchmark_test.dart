// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/engine.dart' show measureAll;
import 'package:test/test.dart';

import 'utils.dart';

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

/// Like the class example: the input, and so the size, is built in setup.
class _SizedInSetup extends SyncBenchmark {
  _SizedInSetup() : super('sized');

  late List<int> input;

  @override
  void setup() => input = List.filled(64, 1);

  @override
  int get size => input.length;

  @override
  Object? run() => input.length;
}

void main() {
  group('SyncBenchmark', () {
    test('a subclass with the default hooks measures, sync or async', () async {
      expect(const _Plain().measureSync(single).samples, 1);
      expect((await const _Plain().measure(single)).samples, 1);
    });

    test('from wraps a closure, its size and hooks', () {
      var runs = 0, setups = 0, teardowns = 0;
      final s = SyncBenchmark.from('fn', () => spin(2) + ++runs,
          size: 3, setup: () => setups++, teardown: () => teardowns++);
      expect(s.measureSync(single).size, 3);
      expect([runs, setups, teardowns], [singleRuns, 1, 1]);
    });
  });

  group('AsyncBenchmark', () {
    test('a subclass with the default hooks measures', () async {
      expect((await const _PlainAsync().measure(single)).samples, 1);
    });

    test('from wraps a closure, its size and hooks', () async {
      var runs = 0, setups = 0, teardowns = 0;
      final a = AsyncBenchmark.from('fn', () async => spin(2) + ++runs,
          size: 3,
          setup: () async => setups++,
          teardown: () async => teardowns++);
      expect((await a.measure(single)).size, 3);
      expect([runs, setups, teardowns], [singleRuns, 1, 1]);
    });

    test('from without a size has size 0', () {
      expect(AsyncBenchmark.from('x', () async => 1).size, 0);
    });
  });

  group('closure benchmarks', () {
    test('measure on their own', () async {
      final m = await ClosureBenchmark('c', () => 1, size: 2).measure(single);
      expect(m.size, 2);
    });

    test('are measured as sync or async by their first result', () async {
      var syncRuns = 0, asyncRuns = 0;
      final table = await closures(
        'mixed',
        {
          'sync': () => spin(2) + ++syncRuns,
          'async': () async => spin(2) + ++asyncRuns,
        },
        options: twoRounds,
        out: StringBuffer(),
      );
      // The first run, a warmup batch, then a settling batch and a sample
      // in round 1 and a sample in round 2.
      expect([syncRuns, asyncRuns], [5, 5]);
      for (final row in table.suites.single.rows) {
        expect(row.cells.single!.samples, 2);
      }
    });

    test('one async only on its first run is measured as async', () async {
      var i = 0;
      await closures(
          'sometimes async', {'x': () => i++ == 0 ? Future.value(1) : spin(2)},
          options: twoRounds, out: StringBuffer());
      expect(i, 5);
    });
  });

  group('SkippedBenchmark', () {
    test('has its name, its reason and no size', () {
      const s = SkippedBenchmark('lib', 'no large inputs');
      expect(s.name, 'lib');
      expect(s.size, 0);
      expect(s.reason, 'no large inputs');
    });

    test('measuring it throws, with the reason when there is one', () {
      expect(
        () => const SkippedBenchmark('lib', 'no large inputs').measure(),
        throwsA(isA<UnsupportedError>().having(
            (e) => e.message, 'message', 'lib is skipped: no large inputs')),
      );
      expect(
        () => const SkippedBenchmark('lib').measure(),
        throwsA(isA<UnsupportedError>()
            .having((e) => e.message, 'message', 'lib is skipped')),
      );
    });

    test('measureAll gives null for it, and measures the others', () async {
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

  group('Benchmark.report', () {
    test('logs one line with the metric, the time, runs and samples', () async {
      final lines = <String>[];
      final b = FixedBenchmark('lib', fixed(2));
      final m = await b.report(options: single, log: lines.add);
      expect(m, same(b.result));
      expect(b.lastOptions, same(single));
      expect(lines, ['lib: 500 MB/s | 2 µs/run (1000 runs, 1 samples)']);
    });

    test('shows runs per second without a size', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2, size: 0)).report(log: lines.add);
      expect(lines.single, startsWith('lib: 500 kops/s |'));
    });

    test('with another metric', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2))
          .report(metric: Metric.runtime, log: lines.add);
      expect(lines.single, startsWith('lib: 2 µs |'));
    });

    test('a size known only after setup still shows throughput', () async {
      final lines = <String>[];
      await _SizedInSetup().report(options: single, log: lines.add);
      expect(lines.single, contains('B/s |'));
    });
  });

  group('Benchmark.compareWith', () {
    test('compares each with the first benchmark and marks the best', () async {
      final lines = <String>[];
      final results = await FixedBenchmark('mine', fixed(2)).compareWith(
        [
          FixedBenchmark('fast', fixed(1)),
          FixedBenchmark('slow', fixed(8)),
          FixedBenchmark('same', fixed(2)),
        ],
        log: lines.add,
      );
      expect(results, hasLength(4));
      expect(lines, [
        'mine: 500 MB/s',
        'fast: 1 GB/s [best] (2x faster)',
        'slow: 125 MB/s (4x slower)',
        'same: 500 MB/s (1x faster)',
      ]);
    });

    test('alone, it marks itself best', () async {
      final lines = <String>[];
      await FixedBenchmark('mine', fixed(2))
          .compareWith([], metric: Metric.rate, log: lines.add);
      expect(lines, ['mine: 500 kops/s [best]']);
    });

    test('shows 1x for equal results', () async {
      // The representative time is the mean of the samples, 3 us here
      // (five samples are too few to trim one): 333.33 MB/s, rounded.
      final same = Measurement.fromSamples([1, 2, 3, 4, 5], size: 1000);
      final lines = <String>[];
      await FixedBenchmark('mine', same)
          .compareWith([FixedBenchmark('other', same)], log: lines.add);
      expect(lines.last, 'other: 333 MB/s [best] (1x faster)');
    });

    test('a size known only after setup still shows throughput', () async {
      final lines = <String>[];
      await _SizedInSetup()
          .compareWith([_SizedInSetup()], options: single, log: lines.add);
      expect(lines, everyElement(contains('B/s')));
    });

    test('verify makes results that disagree an error', () async {
      await expectLater(
        SyncBenchmark.from('A', () => 1).compareWith(
          [SyncBenchmark.from('B', () => 2)],
          options: single,
          verify: true,
          log: (_) {},
        ),
        throwsWith<ResultMismatchError>(
            'ResultMismatchError: "B" returned 2, but "A" returned 1'),
      );
    });
  });

  group('ResultMismatchError', () {
    test('names both benchmarks and shortens long results', () {
      final e = ResultMismatchError('a', 'x' * 100, 'b', 'y');
      expect('$e', startsWith('ResultMismatchError: "b" returned y, but "a"'));
      expect('$e', contains('${'x' * 77}...'));
    });
  });
}
