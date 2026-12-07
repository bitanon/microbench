// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

/// 20 samples within 0.4% of [micros]: enough for a significance test.
Measurement around(double micros) => Measurement.fromSamples(
    [for (var i = 0; i < 20; i++) micros + (i % 5) * micros * 0.001]);

/// One table of one cell `g / r / x` on [environment].
Comparison on(Map<String, String> environment) => Comparison(
      columns: ['x'],
      environment: environment,
      groups: [
        ComparisonGroup('g', [
          ComparisonRow('r', [fixed(1)])
        ]),
      ],
    );

void main() {
  group('BenchmarkDiff classification', () {
    late BenchmarkDiff diff;
    setUpAll(() {
      final before = oneColumn('T', {
        'slower': around(10),
        'faster': around(10),
        'small': around(10),
        'noisy': Measurement.fromSamples([5, 10, 15, 20, 25]),
        'gone': fixed(1),
        'skipped': null,
      });
      final after = oneColumn('T', {
        'slower': around(12),
        'faster': around(8),
        'small': around(10.2), // 2%: under the 5% threshold
        'noisy': Measurement.fromSamples([6, 11, 16, 21, 26]),
        'new': fixed(1),
      });
      diff = BenchmarkDiff([before], [after]);
    });

    test('each cell is a regression, improvement, unchanged, added or removed',
        () {
      final kinds = {for (final c in diff.changes) c.label: c.kind};
      expect(kinds, {
        'T / g / slower / x': ChangeKind.regression,
        'T / g / faster / x': ChangeKind.improvement,
        'T / g / small / x': ChangeKind.unchanged,
        'T / g / noisy / x': ChangeKind.unchanged, // not significant
        'T / g / new / x': ChangeKind.added,
        'T / g / gone / x': ChangeKind.removed,
      });
    });

    test('regressions and improvements list their cells', () {
      expect(
          [for (final c in diff.regressions) c.label], ['T / g / slower / x']);
      expect(
          [for (final c in diff.improvements) c.label], ['T / g / faster / x']);
    });

    test('a change carries its ratio and p-value; added cells no ratio', () {
      expect(diff.threshold, 0.05);
      final slower = diff.changes.first;
      expect(slower.ratio, closeTo(1.2, 1e-9));
      expect(slower.pValue, lessThan(0.05));
      expect(diff.changes.last.ratio, isNull);
    });

    test('without samples, any change past the threshold counts', () {
      final within = BenchmarkDiff(
        [
          oneColumn(null, {'r': fixed(10)})
        ],
        [
          oneColumn('', {'r': fixed(11)})
        ],
        threshold: 0.2,
      );
      // An empty title is left out of the label like a missing one.
      expect(within.changes.single.label, 'g / r / x');
      expect(within.changes.single.kind, ChangeKind.unchanged);
      final past = BenchmarkDiff([
        oneColumn(null, {'r': fixed(10)})
      ], [
        oneColumn(null, {'r': fixed(11)})
      ]);
      expect(past.regressions, hasLength(1));
    });
  });

  group('BenchmarkDiff matching', () {
    test('matches whole path components, not their joined text', () {
      Comparison ambiguous(double time) => Comparison(columns: [
            'x'
          ], groups: [
            ComparisonGroup('A / B', [
              ComparisonRow('C', [fixed(time)])
            ]),
            ComparisonGroup('A', [
              ComparisonRow('B / C', [fixed(1)])
            ]),
          ]);
      final diff = BenchmarkDiff([ambiguous(1)], [ambiguous(2)]);
      expect(diff.changes.map((c) => c.kind),
          [ChangeKind.regression, ChangeKind.unchanged]);
    });

    test('rejects a cell that appears twice in one run', () {
      final t = oneColumn('T', {'r': fixed(1)});
      expect(() => BenchmarkDiff([t, t], []), throwsFormatException);
    });
  });

  group('BenchmarkDiff statistics', () {
    test('summarizes an old result again with the new statistic', () {
      // Saved by an earlier version: the 10th percentile of samples that
      // spread. The new run has the same samples, so once both use the
      // trimmed mean nothing changed.
      final samples = [for (var i = 10; i < 30; i++) i.toDouble()];
      final old =
          Measurement.fromSamples(samples, size: 7, statistic: Statistic.p10);
      final now = Measurement.fromSamples(samples, size: 7);
      expect(now.runtimeMicros / old.runtimeMicros, greaterThan(1.05));
      final diff = BenchmarkDiff([
        oneColumn(null, {'r': old})
      ], [
        oneColumn(null, {'r': now})
      ]);
      final change = diff.changes.single;
      expect(change.kind, ChangeKind.unchanged);
      expect(change.ratio, 1);
      expect(change.before!.statistic, Statistic.trimmedMean);
      expect(change.before!.size, 7);
      expect(diff.warnings, isEmpty);
    });

    test('warns once when old results have no samples to summarize again', () {
      const old = Measurement(
        runtimeMicros: 10,
        bestMicros: 10,
        worstMicros: 10,
        deviationMicros: 0,
        runs: 1,
        samples: 1,
        statistic: Statistic.p10,
      );
      final diff = BenchmarkDiff([
        oneColumn(null, {'r': old, 's': old})
      ], [
        oneColumn(null, {'r': fixed(10), 's': fixed(10)})
      ]);
      expect(diff.warnings, [
        'some cells were summarized by different statistics '
            '(p10 -> trimmed-mean) and have no samples to redo it, so their '
            'times are not comparable.',
      ]);
    });
  });

  group('BenchmarkDiff environment', () {
    test('warns when the runs used a different runtime', () {
      final diff = BenchmarkDiff(
        [
          on({'runtime': 'aot', 'dart': '3.5', 'os': 'linux'})
        ],
        [
          on({'runtime': 'jit', 'dart': '3.5', 'cpus': '8'})
        ],
      );
      expect(diff.warnings, [
        'the runs differ in runtime (aot -> jit), so their times are not '
            'comparable.',
      ]);
      expect(diff.render(), endsWith('Warning: ${diff.warnings.single}\n'));
    });

    test('no warning for no runs or unknown environments', () {
      expect(BenchmarkDiff([], []).warnings, isEmpty);
      expect(BenchmarkDiff([on({})], [on({})]).warnings, isEmpty);
    });
  });

  group('BenchmarkDiff.render', () {
    test('aligns the columns and sums up', () {
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a': fixed(10), 'b': fixed(10), 'gone': fixed(1)})
        ],
        [
          oneColumn(null, {'a': fixed(12), 'b': fixed(9), 'new': fixed(2)})
        ],
      );
      expect(diff.render().split('\n'), [
        'Benchmark     Before  After  Change  Verdict',
        'g / a / x     10 us   12 us  +20%    regression',
        'g / b / x     10 us   9 us   -10%    improvement',
        'g / new / x   -       2 us   -       added',
        'g / gone / x  1 us    -      -       removed',
        '',
        '1 regression, 1 improvement, 1 added, 1 removed',
        '',
      ]);
    });
  });
}
