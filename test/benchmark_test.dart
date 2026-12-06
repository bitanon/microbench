// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('BenchmarkOptions', () {
    test('presets', () {
      const o = BenchmarkOptions.standard;
      expect(o.warmup, const Duration(milliseconds: 100));
      expect(o.batchTarget, const Duration(milliseconds: 50));
      expect([o.samples, o.rounds], [40, 4]);
      expect(o.duration, const Duration(seconds: 2));
      expect(BenchmarkOptions.quick.samples, lessThan(o.samples));
      expect(BenchmarkOptions.thorough.samples, greaterThan(o.samples));
    });
    test('copyWith', () {
      final o = BenchmarkOptions.standard.copyWith(samples: 2);
      expect(o.samples, 2);
      expect(o.duration, BenchmarkOptions.standard.duration);
      final p = o.copyWith(
        warmup: Duration.zero,
        batchTarget: Duration.zero,
        rounds: 1,
        duration: Duration.zero,
      );
      expect(
          [p.warmup, p.batchTarget, p.duration], everyElement(Duration.zero));
      expect([p.samples, p.rounds], [2, 1]);
    });
  });

  group('SkippedBenchmark', () {
    test('cannot be measured', () {
      const s = SkippedBenchmark('lib', 'no large inputs');
      expect(s.name, 'lib');
      expect(s.size, 0);
      expect(s.reason, 'no large inputs');
      expect(
        () => s.measure(),
        throwsA(isA<UnsupportedError>().having(
            (e) => e.message, 'message', 'lib is skipped: no large inputs')),
      );
      expect(
        () => const SkippedBenchmark('lib').measure(),
        throwsA(isA<UnsupportedError>()
            .having((e) => e.message, 'message', 'lib is skipped')),
      );
    });
  });

  group('ratioText', () {
    test('faster and slower', () {
      expect(ratioText(3, 1), '3x faster');
      expect(ratioText(1, 4), '4x slower');
      expect(ratioText(3, 2, '(', ')'), '(1.5x faster)');
    });
    test('empty when equal to two decimals or not positive', () {
      expect(ratioText(1, 1), '');
      expect(ratioText(1.001, 1), '');
      expect(ratioText(0, 1), '');
      expect(ratioText(1, 0), '');
    });
  });

  group('measureRate and measureDiff', () {
    test('measureRate logs one line', () async {
      final lines = <String>[];
      final b = FixedBenchmark('lib', fixed(2));
      final m = await b.measureRate(options: single, log: lines.add);
      expect(m, same(b.result));
      expect(b.lastOptions, same(single));
      expect(lines, ['lib: 4 Gbps | 2 us/run ±0% (1 runs, 1 samples)']);
    });
    test('measureRate shows runs per second without a size', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2, size: 0))
          .measureRate(log: lines.add);
      expect(lines.single, startsWith('lib: 500K ops/s |'));
    });
    test('a size known only after setup still shows throughput', () async {
      final lines = <String>[];
      await _SizedInSetup().measureRate(options: single, log: lines.add);
      expect(lines.single, contains('bps |'));
      lines.clear();
      await _SizedInSetup()
          .measureDiff([_SizedInSetup()], options: single, log: lines.add);
      expect(lines, everyElement(contains('bps')));
    });
    test('measureRate with another metric', () async {
      final lines = <String>[];
      await FixedBenchmark('lib', fixed(2))
          .measureRate(metric: Metric.runtime, log: lines.add);
      expect(lines.single, startsWith('lib: 2 us |'));
    });
    test('measureDiff compares with the first benchmark', () async {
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
    test('measureDiff marks differences that are not significant', () async {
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
    test('measureDiff verifies', () async {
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
    test('long results are shortened in the error', () {
      final e = OutputMismatchError('a', 'x' * 100, 'b', 'y');
      expect('$e', contains('${'x' * 77}...'));
      expect('$e', startsWith('OutputMismatchError: "b" returned y, but "a"'));
    });
    test('measureDiff alone marks itself best', () async {
      final lines = <String>[];
      await FixedBenchmark('mine', fixed(2))
          .measureDiff([], metric: Metric.rate, log: lines.add);
      expect(lines, ['mine: 500K ops/s [best]']);
    });
  });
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
