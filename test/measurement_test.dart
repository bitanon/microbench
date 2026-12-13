// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('Measurement.fromSamples', () {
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
      // Three fast batches and one slow one: the floor stays where the work
      // actually runs.
      final m = Measurement.fromSamples([2, 2, 2, 9],
          runs: 40, statistic: Statistic.p10);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 2);
      expect(m.worstMicros, 9);
      expect(m.runs, 40);
    });

    test('p10: a lone fast outlier does not become the result', () {
      final m = Measurement.fromSamples([1, ...List<double>.filled(9, 2)],
          statistic: Statistic.p10);
      expect(m.runtimeMicros, 2);
      expect(m.bestMicros, 1);
    });

    test('trimmed mean drops the slowest 10% and averages the rest', () {
      // Ten samples: the slowest (a pause, say) is dropped; the other nine,
      // including the occasional slower one, are averaged.
      final m = Measurement.fromSamples([2, 2, 2, 2, 2, 2, 2, 2, 11, 50],
          statistic: Statistic.trimmedMean);
      expect(m.runtimeMicros, 3); // (8 * 2 + 11) / 9
    });

    test('keeps the samples in the order measured, unmodifiable', () {
      final m = sampled([3, 1, 2]);
      expect(m.sampleMicros, [3, 1, 2]);
      expect(() => m.sampleMicros.add(4),
          throwsWith<UnsupportedError>(startsWith('Unsupported operation: ')));
    });

    test('does not reorder the input list', () {
      final input = [3.0, 1.0, 2.0];
      Measurement.fromSamples(input);
      expect(input, [3, 1, 2]);
    });
  });

  group('statistics of the samples', () {
    test('mean, sample standard deviation and CV', () {
      // Python: statistics.stdev([2, 4, 4, 4, 5, 5, 7, 9]) and that over
      // statistics.mean.
      final m = sampled([2, 4, 4, 4, 5, 5, 7, 9]);
      expect(m.meanMicros, 5);
      expect(m.stdDevMicros, closeTo(2.138089935299395, 1e-12));
      expect(m.cv, closeTo(0.427617987059879, 1e-12));
    });

    test('without samples: the runtime, no spread', () {
      final m = fixed(3);
      expect(m.sampleMicros, isEmpty);
      expect(m.meanMicros, 3);
      expect(m.stdDevMicros, 0);
      expect(m.cv, 0);
      expect(fixed(0).cv, 0);
    });
  });

  group('derived values', () {
    test('time units, rate, speed and relative deviation', () {
      final m = Measurement.fromSamples([2, 1, 3],
          size: 1000, statistic: Statistic.p10);
      expect(m.runtimeMillis, 0.001);
      expect(m.runtimeSeconds, 0.000001);
      expect(m.runsPerSecond, 1000000);
      expect(m.throughput, 1e9);
      expect(m.relativeDeviation, 1);
    });

    test('relative deviation and margin are 0 for a zero runtime', () {
      expect(fixed(0).relativeDeviation, 0);
      expect(fixed(0).relativeMargin, 0);
    });
  });

  group('marginMicros', () {
    // Two processes: [1, 2 | 3] and [10 | 11, 12], as rounds.
    const samples = <double>[1, 2, 3, 10, 11, 12];
    Measurement two([Statistic statistic = Statistic.trimmedMean]) =>
        Measurement.fromSamples(samples,
            roundSizes: [2, 1, 1, 2],
            processRounds: [2, 2],
            statistic: statistic);

    test('is half the middle 95% of two-level resampled statistics', () {
      // From an independent Python copy of the bootstrap: xorshift32 seeded
      // with 0x9E3779B9, 1000 draws of processes and then their rounds,
      // half the gap between the 26th and 975th statistic.
      expect(two().marginMicros, closeTo(4.7857142857142865, 1e-12));
      expect(two(Statistic.median).marginMicros, 4.5);
      expect(two().processes, 2);
    });

    test('relativeMargin is the margin over the runtime', () {
      final m = two();
      expect(m.relativeMargin, closeTo(m.marginMicros / m.runtimeMicros, 0));
    });

    test('is unknown (0) for one process, however many samples', () {
      final one = Measurement.fromSamples(samples, roundSizes: [2, 1, 1, 2]);
      expect(one.marginMicros, 0);
      expect(one.processes, 1);
      expect(Measurement.fromSamples([5]).marginMicros, 0);
      expect(fixed(5).marginMicros, 0);
    });

    test('is 0 when the processes agree', () {
      expect(
          Measurement.fromSamples([5, 5, 5, 5],
              roundSizes: [2, 2], processRounds: [1, 1]).marginMicros,
          0);
    });
  });

  group('roundSizes', () {
    test('split the samples, kept in the order measured', () {
      final m = Measurement.fromSamples([3, 1, 2, 5], roundSizes: [3, 1]);
      expect(m.sampleMicros, [3, 1, 2, 5]);
      expect(m.roundSizes, [3, 1]);
      expect(m.bestMicros, 1);
    });
  });

  group('Measurement.pooled', () {
    test('summarizes the samples of all, by the first one\'s statistic', () {
      final a = Measurement.fromSamples([1, 2],
          runs: 20, size: 3, statistic: Statistic.median, roundSizes: [1, 1]);
      final b = Measurement.fromSamples([4, 3, 5], runs: 30, size: 3);
      final m = Measurement.pooled([a, b]);
      // In order; b, whose rounds are unknown, counts as one round.
      expect(m.sampleMicros, [1, 2, 4, 3, 5]);
      expect(m.roundSizes, [1, 1, 3]);
      expect(m.processRounds, [2, 1]);
      expect(m.processes, 2);
      expect(m.samples, 5);
      expect(m.runs, 50);
      expect(m.size, 3);
      expect(m.statistic, Statistic.median);
      expect(m.runtimeMicros, 3);
      expect(m.marginMicros, greaterThan(0));
    });

    test('was measured at the latest time of its parts, if any is known', () {
      final early = DateTime.utc(2026, 1, 1);
      final late = DateTime.utc(2026, 1, 2);
      Measurement at(DateTime? time) =>
          Measurement.fromSamples([1], measuredAt: time);
      expect(
          Measurement.pooled([at(early), at(late), at(null)]).measuredAt, late);
      expect(Measurement.pooled([at(late), at(early)]).measuredAt, late);
      expect(Measurement.pooled([at(null), at(null)]).measuredAt, isNull);
    });
  });

  group('toString', () {
    test('the time per run, runs and samples', () {
      expect(
        Measurement.fromSamples([2, 1, 3]).toString(),
        '2 µs/run (3 runs, 3 samples)',
      );
    });

    test('the confidence margin when there is one', () {
      const pooled = Measurement(
        runtimeMicros: 2,
        bestMicros: 1,
        worstMicros: 3,
        deviationMicros: 1,
        runs: 3,
        samples: 3,
        marginMicros: 0.5,
      );
      expect(pooled.toString(), '2 µs/run ±25% (3 runs, 3 samples)');
    });

    test('the outliers when there are any', () {
      expect(
        Measurement.fromSamples([1, 1, 1, 1, 1, 1, 1, 1, 1, 50]).toString(),
        endsWith('(10 runs, 10 samples, 1 outlier)'),
      );
      expect(
        Measurement.fromSamples([0.01, 1, 1, 1, 1, 1, 1, 1, 1, 50]).toString(),
        endsWith('(10 runs, 10 samples, 2 outliers)'),
      );
    });
  });

  group('outliers', () {
    test('samples beyond 1.5 interquartile ranges of the middle half', () {
      // Quartiles 2.75 and 6.25 (interpolated): the fences are -2.5 and
      // 11.5.
      expect(
        Measurement.fromSamples([1, 2, 3, 4, 5, 6, 7, 11.5]).outliers,
        0,
      );
      expect(
        Measurement.fromSamples([1, 2, 3, 4, 5, 6, 7, 11.6]).outliers,
        1,
      );
    });

    test('slow and fast samples both count', () {
      expect(
        Measurement.fromSamples([0, 10, 10, 10, 10, 10, 10, 20]).outliers,
        2,
      );
    });

    test('none with fewer than 4 samples, or with no samples', () {
      expect(Measurement.fromSamples([1, 1, 100]).outliers, 0);
      expect(fixed(1).outliers, 0);
    });
  });

  group('JSON', () {
    test('round trip for every statistic', () {
      for (final s in Statistic.values) {
        final m = Measurement.fromSamples([2, 1, 3, 7],
            runs: 12, size: 5, statistic: s);
        final back = Measurement.fromJson(m.toJson());
        expect(back.toJson(), m.toJson());
        expect(back.statistic, s);
      }
    });

    test('keeps the samples, rounds, margin and process rounds', () {
      final m = Measurement.fromSamples([1, 2, 3, 10, 11, 12],
          roundSizes: [2, 1, 1, 2], processRounds: [2, 2]);
      final back = Measurement.fromJson(m.toJson());
      expect(back.sampleMicros, [1, 2, 3, 10, 11, 12]);
      expect(back.roundSizes, [2, 1, 1, 2]);
      expect(back.processRounds, [2, 2]);
      expect(back.marginMicros, m.marginMicros);
    });

    test('keeps when it was measured, written only when known', () {
      final at = DateTime.utc(2026, 12, 12, 8, 30, 1, 2, 3);
      final m = Measurement.fromSamples([1, 2], measuredAt: at);
      // Dart 3.0 keeps only milliseconds on the web; newer SDKs keep the
      // microseconds there too.
      expect(
          m.toJson()['measuredAt'],
          at.microsecond == 3
              ? '2026-12-12T08:30:01.002003Z'
              : '2026-12-12T08:30:01.002Z');
      expect(Measurement.fromJson(m.toJson()).measuredAt, at);
      expect(
          Measurement.fromSamples([1]).toJson(), isNot(contains('measuredAt')));
      expect(Measurement.fromJson(fixed(1).toJson()).measuredAt, isNull);
    });
    test('accepts whole numbers as doubles and ints', () {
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
  });

  group('JSON saved by earlier versions', () {
    test('no samples: none', () {
      final json = fixed(1).toJson()..remove('sampleMicros');
      expect(Measurement.fromJson(json).sampleMicros, isEmpty);
    });

    test('no rounds: unknown', () {
      final json = Measurement.fromSamples([1, 2], roundSizes: [2]).toJson()
        ..remove('roundSizes');
      expect(Measurement.fromJson(json).roundSizes, isEmpty);
    });

    test('no margin or process rounds: one process, margin unknown', () {
      final json = Measurement.fromSamples([1, 2, 3, 10, 11, 12],
          roundSizes: [2, 1, 1, 2], processRounds: [2, 2]).toJson()
        ..remove('marginMicros')
        ..remove('processRounds');
      final legacy = Measurement.fromJson(json);
      expect(legacy.marginMicros, 0);
      expect(legacy.processes, 1);
    });

    test('no statistic: the 10th percentile', () {
      final json = Measurement.fromSamples([1, 2, 3]).toJson()
        ..remove('statistic');
      expect(Measurement.fromJson(json).statistic, Statistic.p10);
    });

    test('a statistic removed in 0.10.0: the trimmed mean of the samples', () {
      // 1..9 and 100: the trimmed mean drops the 100, (1 + ... + 9) / 9.
      final samples = [for (var i = 1; i <= 9; i++) i.toDouble(), 100.0];
      for (final label in ['iq-mean', 'hodges-lehmann', 'fenced-mean']) {
        final json = Measurement.fromSamples(samples,
                runs: 30,
                size: 4,
                roundSizes: [5, 5],
                processRounds: [1, 1],
                statistic: Statistic.median)
            .toJson()
          ..['statistic'] = label;
        final m = Measurement.fromJson(json);
        expect(m.statistic, Statistic.trimmedMean, reason: label);
        expect(m.runtimeMicros, 5.0, reason: label);
        expect([
          m.runs,
          m.size,
          m.roundSizes,
          m.processRounds
        ], [
          30,
          4,
          [5, 5],
          [1, 1]
        ], reason: label);
      }
    });
  });

  // An empty or mismatched list is written by the platform after the
  // message, differently on the VM and the web.
  group('rejection', () {
    test('fromSamples rejects no samples', () {
      expect(
          () => Measurement.fromSamples([]),
          throwsWith<ArgumentError>(
              startsWith('Invalid argument (perRunMicros): is empty: ')));
    });

    test('roundSizes must add up to the samples', () {
      expect(
          () => Measurement.fromSamples([1, 2], roundSizes: [1]),
          throwsWith<ArgumentError>(startsWith('Invalid argument (roundSizes): '
              'does not add up to the samples: ')));
    });

    test('processRounds must add up to the rounds', () {
      expect(
          () => Measurement.fromSamples([1, 2, 3, 10, 11, 12],
              roundSizes: [2, 1, 1, 2], processRounds: [2, 1]),
          throwsWith<ArgumentError>(
              startsWith('Invalid argument (processRounds): '
                  'does not add up to the rounds: ')));
    });

    test('pooled needs measurements with samples', () {
      expect(
          () => Measurement.pooled([]),
          throwsWith<ArgumentError>(
              startsWith('Invalid argument (measurements): is empty: ')));
      expect(
          () => Measurement.pooled([fixed(1)]),
          throwsWith<ArgumentError>('Invalid argument (measurements): '
              "has no samples: Instance of 'Measurement'"));
    });

    test('fromJson rejects an unknown statistic', () {
      final json = Measurement.fromSamples([1, 2, 3]).toJson();
      json['statistic'] = 'mode';
      expect(
          () => Measurement.fromJson(json),
          throwsWith<FormatException>(
              'FormatException: Unknown statistic\nmode'));
    });

    test('fromJson rejects a removed statistic without samples', () {
      final json = fixed(1).toJson()
        ..remove('sampleMicros')
        ..['statistic'] = 'fenced-mean';
      expect(
          () => Measurement.fromJson(json),
          throwsWith<FormatException>('FormatException: Statistic removed in '
              'microbench 0.10.0, and no samples to summarize again\n'
              'fenced-mean'));
    });

    test('fromJson rejects a time that is not ISO 8601', () {
      expect(
          () => Measurement.fromJson(
              {...fixed(1).toJson(), 'measuredAt': 'yesterday'}),
          throwsWith<FormatException>(
              'FormatException: Invalid date format\nyesterday'));
    });
  });
}
