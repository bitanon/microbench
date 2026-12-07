// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

void main() {
  // 20 samples, sorted: 1..19 and one 100. Median 10.5 and mean 14.5 from
  // Python's statistics.median and statistics.mean.
  final sorted = [for (var i = 1; i < 20; i++) i.toDouble(), 100.0];

  group('Statistic known answers', () {
    test('p10 is the 10th percentile (index 2 of 20)', () {
      expect(Statistic.p10.of(sorted), 3);
      expect(Statistic.p10.of([5]), 5);
    });

    test('median of an even and an odd count', () {
      expect(Statistic.median.of(sorted), 10.5);
      expect(Statistic.median.of([1, 2, 9]), 2);
    });

    test('interquartileMean averages the middle half (6..15)', () {
      expect(Statistic.interquartileMean.of(sorted), 10.5);
      expect(Statistic.interquartileMean.of([7]), 7);
    });

    test('hodgesLehmann is the median of pairwise averages', () {
      // Python: statistics.median of (a + b) / 2 over all pairs a <= b.
      expect(Statistic.hodgesLehmann.of(sorted), 10.5);
      // Averages 1, 1.5, 2, 5, 5.5, 9: the median is 3.5.
      expect(Statistic.hodgesLehmann.of([1, 2, 9]), 3.5);
    });

    test('trimmedMean drops the slowest 10% (mean of 1..18)', () {
      expect(Statistic.trimmedMean.of(sorted), 9.5);
    });

    test('mean of all samples, (190 + 100) / 20', () {
      expect(Statistic.mean.of(sorted), 14.5);
    });
  });

  group('Statistic.fencedMean', () {
    test('drops samples beyond median + 5 median absolute deviations', () {
      expect(Statistic.fenceDeviations, 5);
      // Median 10.5, deviation 5: the fence is at 35.5, so 100 is dropped.
      expect(Statistic.fencedMean.of(sorted), 10);
    });

    test('a wide spread moves the fence out: nothing dropped', () {
      // Median 7, deviation 4, fence 27.
      expect(Statistic.fencedMean.of([1, 5, 9, 13]), 7);
    });

    test('a tight spread keeps the fence close', () {
      // Median 2.5, deviation 1, fence 7.5.
      expect(Statistic.fencedMean.of([1, 2, 3, 10]), 2);
    });

    test('no spread: anything above the common value is outside', () {
      expect(Statistic.fencedMean.of([2, 2, 2, 9]), 2);
    });
  });

  group('Statistic rare branches', () {
    test('trimmedMean with too few samples to drop one', () {
      expect(Statistic.trimmedMean.of([4, 8]), 6);
    });
  });

  group('Statistic labels', () {
    test('byLabel finds every statistic by its label', () {
      for (final s in Statistic.values) {
        expect(Statistic.byLabel(s.label), s);
      }
    });

    test('labels are kebab-case', () {
      expect(Statistic.trimmedMean.label, 'trimmed-mean');
      expect(Statistic.fencedMean.label, 'fenced-mean');
    });

    test('byLabel returns null for an unknown label', () {
      expect(Statistic.byLabel('mode'), isNull);
    });
  });
}
