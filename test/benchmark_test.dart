// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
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
      final table = await compare(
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
      for (final row in table.groups.single.rows) {
        expect(row.cells.single!.samples, 2);
      }
    });

    test('one async only on its first run is measured as async', () async {
      var i = 0;
      await compare(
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

  group('Benchmark.measureRate', () {
    test('logs one line with the metric, the time, runs and samples', () async {
      final lines = <String>[];
      final b = FixedBenchmark('lib', fixed(2));
      final m = await b.measureRate(options: single, log: lines.add);
      expect(m, same(b.result));
      expect(b.lastOptions, same(single));
      expect(lines, ['lib: 4 Gbps | 2 us/run (1 runs, 1 samples)']);
    });

    test('shows runs per second without a size', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2, size: 0))
          .measureRate(log: lines.add);
      expect(lines.single, startsWith('lib: 500K ops/s |'));
    });

    test('with another metric', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2))
          .measureRate(metric: Metric.runtime, log: lines.add);
      expect(lines.single, startsWith('lib: 2 us |'));
    });

    test('a size known only after setup still shows throughput', () async {
      final lines = <String>[];
      await _SizedInSetup().measureRate(options: single, log: lines.add);
      expect(lines.single, contains('bps |'));
    });
  });

  group('Benchmark.measureDiff', () {
    test('compares each with the first benchmark and marks the best', () async {
      final lines = <String>[];
      final results = await FixedBenchmark('mine', fixed(2)).measureDiff(
        [
          FixedBenchmark('fast', fixed(1)),
          FixedBenchmark('slow', fixed(8)),
          FixedBenchmark('same', fixed(2)),
        ],
        log: lines.add,
      );
      expect(results, hasLength(4));
      expect(lines, [
        'mine: 4 Gbps',
        'fast: 8 Gbps [best] (2x faster)',
        'slow: 1 Gbps (4x slower)',
        'same: 4 Gbps',
      ]);
    });

    test('alone, it marks itself best', () async {
      final lines = <String>[];
      await FixedBenchmark('mine', fixed(2))
          .measureDiff([], metric: Metric.rate, log: lines.add);
      expect(lines, ['mine: 500K ops/s [best]']);
    });

    test('marks differences that are not significant', () async {
      // The representative time is the mean of the samples, 3 us here
      // (five samples are too few to trim one).
      final same = Measurement.fromSamples([1, 2, 3, 4, 5], size: 1000);
      final lines = <String>[];
      await FixedBenchmark('mine', same)
          .measureDiff([FixedBenchmark('other', same)], log: lines.add);
      expect(lines.last, 'other: 2.67 Gbps [best] (≈ same)');
    });

    test('alpha sets what counts as the same', () async {
      // Identical samples give p = 1; an alpha above 1 calls that different.
      final same = Measurement.fromSamples([1, 2, 3, 4, 5], size: 1000);
      final lines = <String>[];
      await FixedBenchmark('mine', same).measureDiff(
          [FixedBenchmark('other', same)],
          alpha: 2, log: lines.add);
      expect(lines.last, isNot(contains('≈ same')));
    });

    test('a size known only after setup still shows throughput', () async {
      final lines = <String>[];
      await _SizedInSetup()
          .measureDiff([_SizedInSetup()], options: single, log: lines.add);
      expect(lines, everyElement(contains('bps')));
    });

    test('verify makes results that disagree an error', () async {
      await expectLater(
        SyncBenchmark.from('A', () => 1).measureDiff(
          [SyncBenchmark.from('B', () => 2)],
          options: single,
          verify: true,
          log: (_) {},
        ),
        throwsA(isA<OutputMismatchError>()),
      );
    });
  });

  group('OutputMismatchError', () {
    test('names both benchmarks and shortens long results', () {
      final e = OutputMismatchError('a', 'x' * 100, 'b', 'y');
      expect('$e', startsWith('OutputMismatchError: "b" returned y, but "a"'));
      expect('$e', contains('${'x' * 77}...'));
    });
  });
}
