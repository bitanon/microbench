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

  test('toString shows the confidence margin', () {
    // The trimmed mean of [1, 2, 3] is 2, with a margin of 1 (see below).
    expect(
      Measurement.fromSamples([2, 1, 3]).toString(),
      '2 us/run ±50% (3 runs, 3 samples)',
    );
  });

  group('marginMicros', () {
    // Expected values from an independent Python copy of the bootstrap:
    // xorshift32 seeded with 0x9E3779B9, 1000 resamples, and half the gap
    // between the 26th and the 975th smallest resampled statistic.
    final ramp = [for (var i = 1; i <= 20; i++) i.toDouble()];

    test('is half the middle 95% of resampled statistics', () {
      expect(Measurement.fromSamples(ramp).marginMicros,
          closeTo(2.666666666666667, 1e-12));
      expect(
          Measurement.fromSamples(ramp, statistic: Statistic.p10).marginMicros,
          3);
      expect(Measurement.fromSamples([1, 2]).marginMicros, 0.5);
    });

    test('is the same for the same samples in any order', () {
      expect(Measurement.fromSamples(ramp.reversed.toList()).marginMicros,
          Measurement.fromSamples(ramp).marginMicros);
    });

    test('is 0 without spread or with one sample', () {
      expect(Measurement.fromSamples([5, 5, 5]).marginMicros, 0);
      expect(Measurement.fromSamples([5]).marginMicros, 0);
      expect(fixed(5).marginMicros, 0);
    });

    test('relativeMargin', () {
      final m = Measurement.fromSamples([1, 2]); // 1.5 +- 0.5
      expect(m.relativeMargin, closeTo(1 / 3, 1e-12));
      expect(fixed(0).relativeMargin, 0);
    });

    test('fromJson reads it, and a file without it means unknown', () {
      final m = Measurement.fromSamples(ramp);
      expect(Measurement.fromJson(m.toJson()).marginMicros, m.marginMicros);
      final old = m.toJson()..remove('marginMicros');
      expect(Measurement.fromJson(old).marginMicros, 0);
    });
  });

  group('pooled', () {
    test('summarizes the samples of all, by the first one\'s statistic', () {
      final a = Measurement.fromSamples([1, 2],
          runs: 20, size: 3, statistic: Statistic.median);
      final b = Measurement.fromSamples([4, 3, 5], runs: 30, size: 3);
      final m = Measurement.pooled([a, b]);
      expect(m.sampleMicros, [1, 2, 3, 4, 5]);
      expect(m.samples, 5);
      expect(m.runs, 50);
      expect(m.size, 3);
      expect(m.statistic, Statistic.median);
      expect(m.runtimeMicros, 3);
      expect(m.marginMicros, greaterThan(0));
    });

    test('needs measurements with samples', () {
      expect(() => Measurement.pooled([]), throwsArgumentError);
      expect(() => Measurement.pooled([fixed(1)]), throwsArgumentError);
    });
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
