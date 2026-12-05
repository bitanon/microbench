// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

class _Counter extends SyncBenchmark {
  _Counter({this.fail = false}) : super('counter', 10);

  final bool fail;
  int runs = 0;
  int setups = 0;
  int teardowns = 0;

  @override
  Object? run() {
    if (fail) throw StateError('boom');
    return ++runs;
  }

  @override
  void setup() => setups++;

  @override
  void teardown() => teardowns++;
}

class _AsyncCounter extends AsyncBenchmark {
  _AsyncCounter({this.fail = false}) : super('async counter', 10);

  final bool fail;
  int runs = 0;
  int setups = 0;
  int teardowns = 0;

  @override
  Future<Object?> run() async {
    if (fail) throw StateError('boom');
    return ++runs;
  }

  @override
  Future<void> setup() async => setups++;

  @override
  Future<void> teardown() async => teardowns++;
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

/// A real, small amount of work for the timing tests.
int _sum(int n) {
  var s = 0;
  for (var i = 0; i < n; i++) {
    s += i;
  }
  return s;
}

void main() {
  group('BenchmarkOptions', () {
    test('defaults', () {
      const o = BenchmarkOptions.standard;
      expect(o.warmup, const Duration(milliseconds: 100));
      expect(o.duration, const Duration(seconds: 2));
      expect(o.batchTarget, const Duration(milliseconds: 25));
      expect(o.minBatch, 10);
      expect(BenchmarkOptions.quick.duration.inMilliseconds, 300);
    });
    test('copyWith', () {
      final o = BenchmarkOptions.standard.copyWith(minBatch: 2);
      expect(o.minBatch, 2);
      expect(o.duration, BenchmarkOptions.standard.duration);
      final p = o.copyWith(
        warmup: Duration.zero,
        duration: Duration.zero,
        batchTarget: Duration.zero,
      );
      expect(p.warmup, Duration.zero);
      expect(p.duration, Duration.zero);
      expect(p.batchTarget, Duration.zero);
      expect(p.minBatch, 2);
    });
    test('batchSize', () {
      const o = BenchmarkOptions(
        batchTarget: Duration(microseconds: 1000),
        minBatch: 5,
      );
      expect(o.batchSize(0, 0), 5); // no warmup data
      expect(o.batchSize(10, 100), 100); // 10 runs/100us -> 100 per 1ms
      // A run slower than the target is measured one per batch, not forced
      // into an oversized batch of minBatch: that is how a slow benchmark
      // still gets several samples in the time budget.
      expect(o.batchSize(1, 1000), 1);
      expect(o.batchSize(1, 5000), 1);
      expect(const BenchmarkOptions(minBatch: 0).batchSize(0, 0), 1);
      // A run slower than the target is one per batch even with no minimum.
      expect(
        const BenchmarkOptions(batchTarget: Duration(microseconds: 1000))
            .batchSize(1, 2000),
        1,
      );
    });
  });

  group('SyncBenchmark', () {
    test('one batch without warmup or duration', () {
      final b = _Counter();
      final m = b.measureSync(single);
      expect(b.runs, 1 + single.minBatch); // first run + one batch
      expect(m.rounds, single.minBatch);
      expect(m.samples, 1);
      expect(m.size, 10);
      expect(b.setups, 1);
      expect(b.teardowns, 1);
    });
    test('measures for at least the duration', () async {
      final b = _Counter();
      final watch = Stopwatch()..start();
      final m = await b.measure(tiny);
      expect(watch.elapsedMicroseconds, greaterThanOrEqualTo(10000));
      expect(m.rounds, greaterThanOrEqualTo(tiny.minBatch));
      expect(b.runs, greaterThan(m.rounds));
      expect(b.setups, 1);
      expect(b.teardowns, 1);
    });
    test('ends before the duration once the low end settles', () {
      // A long duration on a cheap run: it settles in a few dozen batches,
      // so the full budget is not spent.
      final b = SyncBenchmark.from('cheap', () => 1);
      final watch = Stopwatch()..start();
      final m = b.measureSync(
        const BenchmarkOptions(duration: Duration(seconds: 10)),
      );
      final elapsed = watch.elapsedMilliseconds;
      expect(elapsed, lessThan(5000));
      expect(m.samples, greaterThanOrEqualTo(40));
      expect(m.samples, lessThan(500));
    });
    test('a huge minSamples spends the whole duration', () {
      // The escape hatch: no early stop, so the budget is filled.
      final b = SyncBenchmark.from('cheap', () => 1);
      final m = b.measureSync(
        const BenchmarkOptions(
          duration: Duration(milliseconds: 300),
          minSamples: 1 << 30,
        ),
      );
      expect(m.samples, greaterThan(100));
    });
    test('early stop gives the same answer as a fixed budget', () {
      // Same preset twice: the low end repeats, and the early run takes
      // fewer samples than one that is told never to stop early.
      final a = SyncBenchmark.from('a', () => _sum(1000))
          .measureSync(const BenchmarkOptions(duration: Duration(seconds: 2)));
      final b = SyncBenchmark.from('b', () => _sum(1000))
          .measureSync(const BenchmarkOptions(duration: Duration(seconds: 2)));
      final full = SyncBenchmark.from('c', () => _sum(1000)).measureSync(
        const BenchmarkOptions(
          duration: Duration(seconds: 2),
          minSamples: 1 << 30,
        ),
      );
      // The web clock is coarser, so allow a little more there.
      expect(a.runtimeMicros / b.runtimeMicros, closeTo(1, 0.05));
      expect(a.runtimeMicros / full.runtimeMicros, closeTo(1, 0.05));
      expect(a.samples, lessThan(full.samples));
    });
    test('tears down when run throws', () {
      final b = _Counter(fail: true);
      expect(() => b.measureSync(single), throwsStateError);
      expect(b.teardowns, 1);
    });
    test('default setup and teardown', () {
      expect(const _Plain().measureSync(single).rounds, single.minBatch);
    });
    test('from wraps a closure', () {
      var runs = 0, setups = 0, teardowns = 0;
      final b = SyncBenchmark.from(
        'fn',
        () => ++runs,
        size: 3,
        setup: () => setups++,
        teardown: () => teardowns++,
      );
      final m = b.measureSync(single);
      expect(b.name, 'fn');
      expect(m.size, 3);
      expect(runs, 1 + single.minBatch);
      expect([setups, teardowns], [1, 1]);
    });
    test('from without hooks', () {
      final b = SyncBenchmark.from('fn', () => null);
      expect(b.size, 0);
      expect(b.measureSync(single).rounds, single.minBatch);
    });
  });

  group('AsyncBenchmark', () {
    test('one batch without warmup or duration', () async {
      final b = _AsyncCounter();
      final m = await b.measure(single);
      expect(b.runs, 1 + single.minBatch);
      expect(m.rounds, single.minBatch);
      expect(b.setups, 1);
      expect(b.teardowns, 1);
    });
    test('measures for at least the duration', () async {
      final b = _AsyncCounter();
      final m = await b.measure(tiny);
      expect(m.rounds, greaterThanOrEqualTo(tiny.minBatch));
      expect(b.runs, greaterThan(m.rounds));
    });
    test('tears down when run throws', () async {
      final b = _AsyncCounter(fail: true);
      await expectLater(b.measure(single), throwsStateError);
      expect(b.teardowns, 1);
    });
    test('default setup and teardown', () async {
      expect((await const _PlainAsync().measure(single)).rounds, 4);
    });
    test('from wraps a closure', () async {
      var runs = 0, setups = 0, teardowns = 0;
      final b = AsyncBenchmark.from(
        'fn',
        () async => ++runs,
        size: 3,
        setup: () async => setups++,
        teardown: () async => teardowns++,
      );
      final m = await b.measure(single);
      expect(m.size, 3);
      expect(runs, 1 + single.minBatch);
      expect([setups, teardowns], [1, 1]);
    });
    test('from without hooks', () async {
      final b = AsyncBenchmark.from('fn', () async => null);
      expect((await b.measure(single)).rounds, single.minBatch);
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
    test('measureDiff alone marks itself best', () async {
      final lines = <String>[];
      await FixedBenchmark('mine', fixed(2))
          .measureDiff([], metric: Metric.rate, log: lines.add);
      expect(lines, ['mine: 500K ops/s [best]']);
    });
  });
}
