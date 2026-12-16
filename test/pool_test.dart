// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/pool.dart'
    show PooledRuns, SavedRun, isProgramTable, poolRuns, replaceProgramTables;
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

/// An empty table titled [title], saved by [program] when given.
Comparison _saved(String? title, [String? program]) => Comparison(
      title: title,
      columns: const [],
      environment: {if (program != null) 'program': program},
    );

/// The titles of [tables], and the program of each that has one.
List<String> _names(List<Comparison> tables) => [
      for (final t in tables)
        [t.title ?? '-', if (t.environment['program'] case final p?) p]
            .join(' by '),
    ];

void main() {
  group('isProgramTable', () {
    test('a table and a program with names: whether they are the same', () {
      expect(isProgramTable(_saved(null, 'a.dart'), 'a.dart', false), isTrue);
      expect(isProgramTable(_saved('T', 'b.dart'), 'a.dart', true), isFalse);
    });

    test('otherwise when either has no name', () {
      for (final otherwise in [true, false]) {
        expect(isProgramTable(_saved('T'), 'a.dart', otherwise), otherwise);
        expect(
            isProgramTable(_saved('T', 'a.dart'), null, otherwise), otherwise);
      }
    });
  });

  group('replaceProgramTables', () {
    test("in place of the program's tables, keeping the others in order", () {
      final saved = [
        _saved(null, 'a.dart'),
        _saved('T', 'b.dart'),
        _saved(null, 'c.dart'),
        _saved('U', 'b.dart'),
      ];
      final tables = [_saved('T', 'b.dart'), _saved('V', 'b.dart')];
      expect(_names(replaceProgramTables(saved, tables, 'b.dart')), [
        '- by a.dart',
        'T by b.dart',
        'V by b.dart',
        '- by c.dart',
      ]);
    });

    test('last when the file has none of them', () {
      expect(
          _names(replaceProgramTables(
              [_saved('A', 'a.dart')], [_saved('B', 'b.dart')], 'b.dart')),
          ['A by a.dart', 'B by b.dart']);
    });

    test('without names: in place of the tables of the same titles', () {
      final saved = [_saved('A'), _saved('T'), _saved('B'), _saved('T')];
      expect(_names(replaceProgramTables(saved, [_saved('T')], null)),
          ['A', 'T', 'B']);
      // A program with a name replaces the tables saved without one by
      // title, as in a file saved before microbench recorded programs.
      expect(
          _names(
              replaceProgramTables(saved, [_saved('T', 'b.dart')], 'b.dart')),
          ['A', 'T by b.dart', 'B']);
    });
  });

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

  group('poolRuns', () {
    test(
        "the last run's tables, each cell pooled with the others' at its "
        'place', () {
      final pooled = poolRuns([
        [_table('T', 10), _table('T', 100)],
        [_table('T', 20), _table('T', 200)],
        [_table('T', 30), _table('T', 300)],
      ]);
      expect(pooled, hasLength(2));
      final [first, second] = pooled;
      List<double> samples(Comparison t, int row, int column) =>
          t.suites.single.rows[row].cells[column]!.sampleMicros;
      // The last run first, as the last process of --processes pools them.
      expect(samples(first, 0, 0), [30, 31, 10, 11, 20, 21]);
      expect(samples(first, 1, 0), [33, 13, 23]);
      expect(samples(second, 0, 1), [302, 102, 202]);
      expect(first.suites.single.rows[1].cells[1], isNull);
    });

    test('keeps what each table and suite says of itself', () {
      final last = Comparison(
        title: 'T',
        columns: ['x'],
        suiteHeader: 'S',
        rowHeader: 'R',
        metric: Metric.runtime,
        baseline: 1,
        alpha: 0.01,
        environment: const {'runtime': 'js'},
        suites: [
          ComparisonSuite(
              'g',
              [
                ComparisonRow('a', [
                  _m(const [5])
                ]),
              ],
              baseline: -1),
        ],
      );
      final [table] = poolRuns([
        [last],
      ]);
      expect(table.title, 'T');
      expect(table.columns, ['x']);
      expect(table.suiteHeader, 'S');
      expect(table.rowHeader, 'R');
      expect(table.metric, Metric.runtime);
      expect(table.baseline, 1);
      expect(table.alpha, 0.01);
      expect(table.environment, {'runtime': 'js'});
      expect(table.suites.single.baseline, -1);
      expect(table.suites.single.rows.single.cells.single!.sampleMicros, [5]);
    });

    test('none from no runs', () {
      expect(poolRuns(const []), isEmpty);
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
