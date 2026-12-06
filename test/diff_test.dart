// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

Comparison table(String? title, Map<String, Measurement?> rows) => Comparison(
      title: title,
      columns: ['x'],
      groups: [
        ComparisonGroup('g', [
          for (final e in rows.entries) ComparisonRow(e.key, [e.value]),
        ]),
      ],
    );

Measurement around(double micros) => Measurement.fromSamples(
    [for (var i = 0; i < 20; i++) micros + (i % 5) * micros * 0.001]);

void main() {
  test('warns when the runs used a different environment', () {
    Comparison on(Map<String, String> environment) => Comparison(
          columns: ['x'],
          environment: environment,
          groups: [
            ComparisonGroup('g', [
              ComparisonRow('r', [fixed(1)])
            ]),
          ],
        );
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
    expect(BenchmarkDiff([], []).warnings, isEmpty);
    expect(BenchmarkDiff([on({})], [on({})]).warnings, isEmpty);
  });

  test('matches path components and reports duplicate cells', () {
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
    final before = ambiguous(1);
    final diff = BenchmarkDiff([before], [ambiguous(2)]);
    expect(diff.changes.map((c) => c.kind),
        [ChangeKind.regression, ChangeKind.unchanged]);
    expect(() => BenchmarkDiff([before, before], []), throwsFormatException);
  });
  test('classifies every change', () {
    final before = table('T', {
      'slower': around(10),
      'faster': around(10),
      'small': around(10),
      'noisy': Measurement.fromSamples([5, 10, 15, 20, 25]),
      'gone': fixed(1),
      'skipped': null,
    });
    final after = table('T', {
      'slower': around(12),
      'faster': around(8),
      'small': around(10.2), // 2%: under the 5% threshold
      'noisy': Measurement.fromSamples([6, 11, 16, 21, 26]),
      'new': fixed(1),
    });
    final diff = BenchmarkDiff([before], [after]);
    final kinds = {for (final c in diff.changes) c.label: c.kind};
    expect(kinds, {
      'T / g / slower / x': ChangeKind.regression,
      'T / g / faster / x': ChangeKind.improvement,
      'T / g / small / x': ChangeKind.unchanged,
      'T / g / noisy / x': ChangeKind.unchanged, // not significant
      'T / g / new / x': ChangeKind.added,
      'T / g / gone / x': ChangeKind.removed,
    });
    expect([for (final c in diff.regressions) c.label], ['T / g / slower / x']);
    expect(
        [for (final c in diff.improvements) c.label], ['T / g / faster / x']);
    expect(diff.threshold, 0.05);
    final slower = diff.changes.first;
    expect(slower.ratio, closeTo(1.2, 1e-9));
    expect(slower.pValue, lessThan(0.05));
    expect(diff.changes.last.ratio, isNull);
  });

  test('without samples, any change past the threshold counts', () {
    final diff = BenchmarkDiff(
      [
        table(null, {'r': fixed(10)})
      ],
      [
        table('', {'r': fixed(11)})
      ],
      threshold: 0.2,
    );
    expect(diff.changes.single.label, 'g / r / x');
    expect(diff.changes.single.kind, ChangeKind.unchanged);
    expect(
      BenchmarkDiff([
        table(null, {'r': fixed(10)})
      ], [
        table(null, {'r': fixed(11)})
      ]).regressions,
      hasLength(1),
    );
  });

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
      table(null, {'r': old})
    ], [
      table(null, {'r': now})
    ]);
    final change = diff.changes.single;
    expect(change.kind, ChangeKind.unchanged);
    expect(change.ratio, 1);
    expect(change.before!.statistic, Statistic.trimmedMean);
    expect(change.before!.size, 7);
    expect(diff.warnings, isEmpty);
  });

  test('warns when an old result has no samples to summarize again', () {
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
      table(null, {'r': old, 's': old})
    ], [
      table(null, {'r': fixed(10), 's': fixed(10)})
    ]);
    expect(diff.warnings, [
      'some cells were summarized by different statistics '
          '(p10 -> trimmed-mean) and have no samples to redo it, so their '
          'times are not comparable.',
    ]);
  });

  test('render aligns columns and sums up', () {
    final diff = BenchmarkDiff(
      [
        table(null, {'a': fixed(10), 'b': fixed(10), 'gone': fixed(1)})
      ],
      [
        table(null, {'a': fixed(12), 'b': fixed(9), 'new': fixed(2)})
      ],
    );
    final lines = diff.render().split('\n');
    expect(lines[0], 'Benchmark     Before  After  Change  Verdict');
    expect(lines[1], 'g / a / x     10 us   12 us  +20%    regression');
    expect(lines[2], 'g / b / x     10 us   9 us   -10%    improvement');
    expect(lines[3], 'g / new / x   -       2 us   -       added');
    expect(lines[4], 'g / gone / x  1 us    -      -       removed');
    expect(lines[5], '');
    expect(lines[6], '1 regression, 1 improvement, 1 added, 1 removed');
  });
}
