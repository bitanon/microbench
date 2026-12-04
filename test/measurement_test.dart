// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('fromSamples', () {
    test('odd count: median, extremes and deviation', () {
      final m = Measurement.fromSamples([3, 1, 2], size: 8);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 1);
      expect(m.worstMicros, 3);
      expect(m.deviationMicros, 1); // |devs| = 0, 1, 1
      expect(m.samples, 3);
      expect(m.rounds, 3);
      expect(m.size, 8);
    });
    test('even count averages the middle pair', () {
      final m = Measurement.fromSamples([10, 1, 3, 2], rounds: 40);
      expect(m.runtimeMicros, 2.5);
      expect(m.deviationMicros, 1); // |devs| = .5, .5, 1.5, 7.5
      expect(m.rounds, 40);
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
    expect(m.runtimeMillis, 0.002);
    expect(m.runtimeSeconds, 0.000002);
    expect(m.rate, 500000);
    expect(m.speed, 5e8);
    expect(m.relativeDeviation, 0.5);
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
