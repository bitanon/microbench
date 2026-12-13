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

    test('trimmedMean drops the slowest 10% (mean of 1..18)', () {
      expect(Statistic.trimmedMean.of(sorted), 9.5);
    });

    test('mean of all samples, (190 + 100) / 20', () {
      expect(Statistic.mean.of(sorted), 14.5);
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

    test('the four labels, kebab-case', () {
      expect([for (final s in Statistic.values) s.label],
          ['p10', 'median', 'trimmed-mean', 'mean']);
    });

    test('byLabel returns null for an unknown label', () {
      expect(Statistic.byLabel('mode'), isNull);
    });
  });
}
