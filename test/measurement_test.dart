// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('fromSamples', () {
    test('odd count: low end, extremes and deviation', () {
      final m = Measurement.fromSamples([3, 1, 2], size: 8);
      // The representative time is the 10th percentile of the samples:
      // interference only ever slows a batch, so the floor is the cost.
      expect(m.runtimeMicros, 1);
      expect(m.bestMicros, 1);
      expect(m.worstMicros, 3);
      expect(m.deviationMicros, 1); // |devs| from the median 2: 0, 1, 1
      expect(m.samples, 3);
      expect(m.rounds, 3);
      expect(m.size, 8);
    });
    test('a slower batch does not move the representative time', () {
      // Same three fast batches, plus one slow one: the median would move
      // to 2, the floor stays where the work actually runs.
      final m = Measurement.fromSamples([2, 2, 2, 9], rounds: 40);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 2);
      expect(m.worstMicros, 9);
      expect(m.rounds, 40);
    });
    test('a lone fast outlier does not become the result', () {
      // Nine normal samples and one lucky low one: the 10th percentile
      // still sits on the typical floor, not on the outlier.
      final m = Measurement.fromSamples([1, ...List<double>.filled(9, 2)]);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 1);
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

  test('derived values', () {
    final m = Measurement.fromSamples([2, 1, 3], size: 1000);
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
      '1 us/run ±100% (3 runs, 3 samples)',
    );
  });

  test('JSON round trip', () {
    final m = Measurement.fromSamples([2, 1, 3, 7], rounds: 12, size: 5);
    final back = Measurement.fromJson(m.toJson());
    expect(back.toJson(), m.toJson());
  });

  test('fromJson accepts whole numbers as doubles and ints', () {
    final m = Measurement.fromJson({
      'runtimeMicros': 2,
      'bestMicros': 1,
      'worstMicros': 3,
      'deviationMicros': 1,
      'rounds': 3.0,
      'samples': 3,
      'size': 0,
    });
    expect(m.runtimeMicros, 2.0);
    expect(m.rounds, 3);
  });
}
