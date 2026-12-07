// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

void main() {
  group('BenchmarkOptions presets', () {
    test('standard: 100 ms warmup, 50 ms batches, 40 samples in 4 rounds, 2 s',
        () {
      const o = BenchmarkOptions.standard;
      expect(o.warmup, const Duration(milliseconds: 100));
      expect(o.batchTarget, const Duration(milliseconds: 50));
      expect(o.samples, 40);
      expect(o.rounds, 4);
      expect(o.duration, const Duration(seconds: 2));
    });

    test('quick takes fewer samples and full more than standard', () {
      const standard = BenchmarkOptions.standard;
      expect(BenchmarkOptions.quick.samples, lessThan(standard.samples));
      expect(BenchmarkOptions.full.samples, greaterThan(standard.samples));
    });

    test('every preset summarizes by the trimmed mean', () {
      for (final o in [
        BenchmarkOptions.standard,
        BenchmarkOptions.quick,
        BenchmarkOptions.full,
      ]) {
        expect(o.statistic, Statistic.trimmedMean);
      }
    });
  });

  group('BenchmarkOptions.copyWith', () {
    test('changes only the fields given', () {
      final o = BenchmarkOptions.standard.copyWith(samples: 2);
      expect(o.samples, 2);
      expect(o.warmup, BenchmarkOptions.standard.warmup);
      expect(o.batchTarget, BenchmarkOptions.standard.batchTarget);
      expect(o.rounds, BenchmarkOptions.standard.rounds);
      expect(o.duration, BenchmarkOptions.standard.duration);
      expect(o.statistic, BenchmarkOptions.standard.statistic);
    });

    test('changes every field', () {
      final p = BenchmarkOptions.standard.copyWith(
        warmup: Duration.zero,
        batchTarget: Duration.zero,
        samples: 2,
        rounds: 1,
        duration: Duration.zero,
        statistic: Statistic.median,
      );
      expect(
          [p.warmup, p.batchTarget, p.duration], everyElement(Duration.zero));
      expect([p.samples, p.rounds], [2, 1]);
      expect(p.statistic, Statistic.median);
    });

    test('keeps a statistic that was changed before', () {
      final median =
          BenchmarkOptions.full.copyWith(statistic: Statistic.median);
      expect(median.samples, BenchmarkOptions.full.samples);
      expect(median.copyWith(samples: 3).statistic, Statistic.median);
    });
  });
}
