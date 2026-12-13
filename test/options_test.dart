// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

void main() {
  group('MeasureOptions presets', () {
    test('standard: 100 ms warmup, 50 ms batches, 40 samples in 4 rounds, 2 s',
        () {
      const o = MeasureOptions.standard;
      expect(o.warmup, const Duration(milliseconds: 100));
      expect(o.batchTarget, const Duration(milliseconds: 50));
      expect(o.samples, 40);
      expect(o.rounds, 4);
      expect(o.duration, const Duration(seconds: 2));
    });

    test('quick takes fewer samples and full more than standard', () {
      const standard = MeasureOptions.standard;
      expect(MeasureOptions.quick.samples, lessThan(standard.samples));
      expect(MeasureOptions.full.samples, greaterThan(standard.samples));
    });

    test('every preset summarizes by the trimmed mean', () {
      for (final o in [
        MeasureOptions.standard,
        MeasureOptions.quick,
        MeasureOptions.full,
      ]) {
        expect(o.statistic, Statistic.trimmedMean);
      }
    });
  });

  group('MeasureOptions.copyWith', () {
    test('changes only the fields given', () {
      final o = MeasureOptions.standard.copyWith(samples: 2);
      expect(o.samples, 2);
      expect(o.warmup, MeasureOptions.standard.warmup);
      expect(o.batchTarget, MeasureOptions.standard.batchTarget);
      expect(o.rounds, MeasureOptions.standard.rounds);
      expect(o.duration, MeasureOptions.standard.duration);
      expect(o.statistic, MeasureOptions.standard.statistic);
    });

    test('changes every field', () {
      final p = MeasureOptions.standard.copyWith(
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
      final median = MeasureOptions.full.copyWith(statistic: Statistic.median);
      expect(median.samples, MeasureOptions.full.samples);
      expect(median.copyWith(samples: 3).statistic, Statistic.median);
    });
  });
}
