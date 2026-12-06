// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('fromSamples', () {
    test('odd count: trimmed mean, extremes and deviation', () {
      final m = Measurement.fromSamples([3, 1, 2], size: 8);
      // The default is the trimmed mean: 10% of three samples rounds down
      // to none dropped, so it is the mean of all three.
      expect(m.runtimeMicros, 2);
      expect(m.statistic, Statistic.trimmedMean);
      expect(m.bestMicros, 1);
      expect(m.worstMicros, 3);
      expect(m.deviationMicros, 1); // |devs| from the median 2: 0, 1, 1
      expect(m.samples, 3);
      expect(m.runs, 3);
      expect(m.size, 8);
    });
    test('p10: a slower batch does not move the representative time', () {
      // Same three fast batches, plus one slow one: the floor stays where
      // the work actually runs.
      final m = Measurement.fromSamples([2, 2, 2, 9],
          runs: 40, statistic: Statistic.p10);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 2);
      expect(m.worstMicros, 9);
      expect(m.runs, 40);
    });
    test('p10: a lone fast outlier does not become the result', () {
      // Nine normal samples and one lucky low one: the 10th percentile
      // still sits on the typical floor, not on the outlier.
      final m = Measurement.fromSamples([1, ...List<double>.filled(9, 2)],
          statistic: Statistic.p10);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 1);
    });
    test('trimmed mean drops the slowest 10% and averages the rest', () {
      // Ten samples: the slowest one (a pause, say) is dropped, and the
      // other nine, including the occasional slower one, are averaged.
      final m = Measurement.fromSamples([2, 2, 2, 2, 2, 2, 2, 2, 11, 50],
          statistic: Statistic.trimmedMean);
      expect(m.runtimeMicros, 3); // (8 * 2 + 11) / 9
    });
    test('does not reorder the input', () {
      final input = [3.0, 1.0, 2.0];
      Measurement.fromSamples(input);
      expect(input, [3, 1, 2]);
    });
    test('rejects no samples', () {
      expect(() => Measurement.fromSamples([]), throwsArgumentError);
    });
  });

  group('Statistic', () {
    // 20 samples, sorted: 1..19 and one 100.
    final sorted = [for (var i = 1; i < 20; i++) i.toDouble(), 100.0];
    test('p10 is the 10th percentile', () {
      expect(Statistic.p10.of(sorted), 3); // index 2
      expect(Statistic.p10.of([5]), 5);
    });
    test('median', () {
      expect(Statistic.median.of(sorted), 10.5);
      expect(Statistic.median.of([1, 2, 9]), 2);
    });
    test('interquartileMean averages the middle half', () {
      expect(Statistic.interquartileMean.of(sorted), 10.5); // mean of 6..15
      expect(Statistic.interquartileMean.of([7]), 7);
    });
    test('hodgesLehmann is the median of pairwise averages', () {
      expect(Statistic.hodgesLehmann.of(sorted), 10.5);
      // Averages 1, 1.5, 2, 5, 5.5, 9: the median is 3.5.
      expect(Statistic.hodgesLehmann.of([1, 2, 9]), 3.5);
    });
    test('fencedMean drops samples beyond the fence', () {
      // Median 10.5, median absolute deviation 5: the fence is at 35.5, so
      // 100 is dropped and the rest averaged.
      expect(Statistic.fencedMean.of(sorted), 10);
      // A wide spread moves the fence out (median 7, deviation 4, fence
      // 27): nothing is dropped.
      expect(Statistic.fencedMean.of([1, 5, 9, 13]), 7);
      // A tight spread keeps it close (median 2.5, deviation 1, fence 7.5).
      expect(Statistic.fencedMean.of([1, 2, 3, 10]), 2);
      // No spread: anything above the common value is outside.
      expect(Statistic.fencedMean.of([2, 2, 2, 9]), 2);
      expect(Statistic.fenceDeviations, 5);
    });
    test('trimmedMean drops the slowest 10%', () {
      expect(Statistic.trimmedMean.of(sorted), 9.5); // mean of 1..18
      expect(Statistic.trimmedMean.of([4, 8]), 6); // too few to drop
    });
    test('mean', () {
      expect(Statistic.mean.of(sorted), 14.5); // (190 + 100) / 20
    });
    test('byLabel', () {
      for (final s in Statistic.values) {
        expect(Statistic.byLabel(s.label), s);
      }
      expect(Statistic.trimmedMean.label, 'trimmed-mean');
      expect(Statistic.fencedMean.label, 'fenced-mean');
      expect(Statistic.byLabel('mode'), isNull);
    });
    test('the default of the options and their presets', () {
      expect(BenchmarkOptions.standard.statistic, Statistic.trimmedMean);
      expect(BenchmarkOptions.quick.statistic, Statistic.trimmedMean);
      expect(BenchmarkOptions.thorough.statistic, Statistic.trimmedMean);
      final median =
          BenchmarkOptions.thorough.copyWith(statistic: Statistic.median);
      expect(median.statistic, Statistic.median);
      expect(median.samples, BenchmarkOptions.thorough.samples);
      expect(median.copyWith(samples: 3).statistic, Statistic.median);
    });
  });

  test('derived values', () {
    final m = Measurement.fromSamples([2, 1, 3],
        size: 1000, statistic: Statistic.p10);
    expect(m.runtimeMillis, 0.001);
    expect(m.runtimeSeconds, 0.000001);
    expect(m.rate, 1000000);
    expect(m.speed, 1e9);
    expect(m.relativeDeviation, 1);
  });

  test('relativeDeviation is 0 for a zero runtime', () {
    expect(fixed(0).relativeDeviation, 0);
  });

  test('toString', () {
    expect(
      Measurement.fromSamples([2, 1, 3]).toString(),
      '2 us/run ±50% (3 runs, 3 samples)',
    );
  });

  test('JSON round trip', () {
    for (final s in Statistic.values) {
      final m = Measurement.fromSamples([2, 1, 3, 7],
          runs: 12, size: 5, statistic: s);
      final back = Measurement.fromJson(m.toJson());
      expect(back.toJson(), m.toJson());
      expect(back.statistic, s);
    }
  });

  test('fromJson: saved before the statistic was recorded means p10', () {
    final json = Measurement.fromSamples([1, 2, 3]).toJson()
      ..remove('statistic');
    expect(Measurement.fromJson(json).statistic, Statistic.p10);
  });

  test('fromJson rejects an unknown statistic', () {
    final json = Measurement.fromSamples([1, 2, 3]).toJson();
    json['statistic'] = 'mode';
    expect(() => Measurement.fromJson(json), throwsFormatException);
  });

  test('fromJson accepts whole numbers as doubles and ints', () {
    final m = Measurement.fromJson({
      'runtimeMicros': 2,
      'bestMicros': 1,
      'worstMicros': 3,
      'deviationMicros': 1,
      'runs': 3.0,
      'samples': 3,
      'size': 0,
    });
    expect(m.runtimeMicros, 2.0);
    expect(m.runs, 3);
  });
}
