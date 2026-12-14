// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/pool.dart' show PooledRuns, SavedRun;
import 'package:test/test.dart';

import 'utils.dart';

Measurement _m(List<double> samples) => Measurement.fromSamples(samples);

/// A table titled [title] with suite `g` and rows `a` (in both columns) and
/// `b` (skipped in the second), all samples offset by [base].
Comparison _table(String? title, double base) => Comparison(
      title: title,
      columns: ['x', 'y'],
      baseline: 1,
      suites: [
        ComparisonSuite(
            'g',
            [
              ComparisonRow('a', [
                _m([base, base + 1]),
                _m([base + 2]),
              ]),
              ComparisonRow('b', [
                _m([base + 3]),
                null
              ]),
            ],
            baseline: 0),
      ],
    );

void main() {
  group('PooledRuns', () {
    test('pools a cell with the cells at its place in the other runs', () {
      final runs = PooledRuns([
        [_table('T', 10)],
        [_table('T', 20)],
      ]);
      Measurement? pooled(String row, String column, Measurement m) =>
          runs.cell('T', 0, 'g', row, column, m);
      expect(
          pooled('a', 'x', _m([1, 2]))!.sampleMicros, [1, 2, 10, 11, 20, 21]);
      expect(pooled('a', 'y', _m([3]))!.sampleMicros, [3, 12, 22]);
      expect(pooled('b', 'x', _m([4]))!.sampleMicros, [4, 13, 23]);
    });

    test('matches tables of the same title in order', () {
      final runs = PooledRuns([
        [_table('T', 10), _table(null, 60), _table('T', 200)],
      ]);
      expect(runs.cell('T', 1, 'g', 'a', 'y', _m([102]))!.sampleMicros,
          [102, 202]);
      expect(
          runs.cell(null, 0, 'g', 'a', 'y', _m([52]))!.sampleMicros, [52, 62]);
    });

    test('a cell the others lack or skipped stays as measured', () {
      final runs = PooledRuns([
        [_table('T', 10)],
      ]);
      final m = _m([1]);
      expect(runs.cell('T', 0, 'g', 'b', 'y', m), same(m)); // skipped
      expect(runs.cell('T', 0, 'g', 'new', 'x', m), same(m)); // absent
      expect(runs.cell('T', 0, 'g', 'a', 'x', null), isNull);
    });

    test('table counts the tables of each title', () {
      final runs = PooledRuns(const []);
      expect([runs.table('T'), runs.table(null), runs.table('T')], [0, 0, 1]);
    });
  });

  group('SavedRun', () {
    // T: g / a [x, y], g / b [x, skipped]; then a second table titled T.
    final saved = SavedRun([_table('T', 1), _table('T', 100)]);
    const xy = ['x', 'y'];

    test('lacks a cell only when no table, suite, row or column has it', () {
      expect(saved.lacks('T', 0, 'g', ['a', 'b'], xy), false);
      expect(saved.lacks('T', 1, 'g', ['b', 'a'], ['y']), false);
      expect(saved.lacks('T', 0, 'g', ['a', 'new'], xy), true);
      expect(saved.lacks('T', 0, 'g', ['a'], ['x', 'z']), true);
      expect(saved.lacks('T', 0, 'h', ['a'], xy), true);
      expect(saved.lacks('T', 2, 'g', ['a'], xy), true);
      expect(saved.lacks(null, 0, 'g', ['a'], xy), true);
    });

    test('table counts the tables of each title', () {
      final run = SavedRun(const []);
      expect([run.table('T'), run.table(null), run.table('T')], [0, 0, 1]);
    });

    test('suite: the rows asked for in their order, skipped cells kept', () {
      final g = saved.suite('T', 1, 'g', ['b', 'a'], xy, Statistic.trimmedMean);
      expect(g.name, 'g');
      expect(g.baseline, isNull);
      expect(g.rows.map((r) => r.name), ['b', 'a']);
      expect(g.rows[0].cells[0]!.sampleMicros, [103]);
      expect(g.rows[0].cells[1], isNull);
      expect(g.rows[1].cells[0]!.sampleMicros, [100, 101]);
    });

    test('suite: summarized again by the statistic asked for', () {
      final at = DateTime.utc(2026);
      final run = SavedRun([
        oneColumn('T', {
          'r': Measurement.fromSamples([1, 2, 30],
              roundSizes: [2, 1], measuredAt: at),
          'bare': fixed(4),
        }),
      ]);
      final cells = [
        for (final r
            in run.suite('T', 0, 'g', ['r', 'bare'], ['x'], Statistic.p10).rows)
          r.cells.single!,
      ];
      expect(cells[0].statistic, Statistic.p10);
      expect(cells[0].roundSizes, [2, 1]);
      expect(cells[0].measuredAt, at);
      // Without samples, as saved.
      expect(cells[1].statistic, Statistic.trimmedMean);
      expect(cells[1].runtimeMicros, 4);
    });

    test('environmentChanges: runtime, Dart, OS and processors, once each', () {
      Comparison on(Map<String, String> environment) =>
          Comparison(columns: ['x'], environment: environment);
      final run = SavedRun([
        on({'runtime': 'aot', 'dart': '3.1', 'os': 'linux', 'time': 't1'}),
        on({'runtime': 'aot', 'dart': '3.1', 'cpus': '8'}),
        on({}),
      ]);
      expect(
          run.environmentChanges({
            'runtime': 'aot',
            'dart': '3.2',
            'os': 'linux',
            'cpus': '4',
            'time': 't2',
          }),
          ['dart (3.1 -> 3.2)', 'cpus (8 -> 4)']);
      expect(run.environmentChanges({}), isEmpty);
    });

    test('environmentChanges: another microbench major or minor version', () {
      Comparison by(String? version) => Comparison(
          columns: ['x'],
          environment: {if (version != null) 'microbench': version});
      expect(
          SavedRun([by('0.10.0')]).environmentChanges({'microbench': '0.10.3'}),
          isEmpty);
      expect(
          SavedRun([by('0.10.0')]).environmentChanges({'microbench': '0.11.0'}),
          ['microbench (0.10 -> 0.11)']);
      // Saved before microbench recorded its version.
      expect(SavedRun([by(null)]).environmentChanges({'microbench': '0.10.0'}),
          ['microbench (0.9 or older -> 0.10)']);
      // Nothing to compare with.
      expect(SavedRun([by('0.10.0')]).environmentChanges({}), isEmpty);
    });
  });
}
