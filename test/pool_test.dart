// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/pool.dart' show SavedRun;
import 'package:test/test.dart';

import 'utils.dart';

Measurement _m(List<double> samples) => Measurement.fromSamples(samples);

/// A table titled [title] with group `g` and rows `a` (in both columns) and
/// `b` (skipped in the second), all samples offset by [base].
Comparison _table(String? title, double base) => Comparison(
      title: title,
      columns: ['x', 'y'],
      baseline: 1,
      groups: [
        ComparisonGroup(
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
  group('poolComparisons', () {
    test('pools every cell with the same place in the other runs', () {
      final t = poolComparisons([
        [_table('T', 1)],
        [_table('T', 10)],
        [_table('T', 20)],
      ]).single;
      expect(t.title, 'T');
      expect(t.columns, ['x', 'y']);
      expect(t.baseline, 1);
      final g = t.groups.single;
      expect(g.baseline, 0);
      expect(g.rows[0].cells[0]!.sampleMicros, [1, 2, 10, 11, 20, 21]);
      expect(g.rows[0].cells[1]!.sampleMicros, [3, 12, 22]);
      expect(g.rows[1].cells[0]!.sampleMicros, [4, 13, 23]);
      expect(g.rows[1].cells[1], isNull);
    });

    test('matches tables of the same title in order', () {
      final pooled = poolComparisons([
        [_table('T', 1), _table('T', 100), _table(null, 50)],
        [_table('T', 10), _table(null, 60), _table('T', 200)],
      ]);
      Measurement first(Comparison t) => t.groups.single.rows[0].cells[1]!;
      expect(first(pooled[0]).sampleMicros, [3, 12]);
      expect(first(pooled[1]).sampleMicros, [102, 202]);
      expect(first(pooled[2]).sampleMicros, [52, 62]);
    });

    test('keeps cells the other runs lack, and ignores what only they have',
        () {
      final other = Comparison(
          columns: ['x', 'z'],
          title: 'T',
          groups: [
            ComparisonGroup('g', [
              ComparisonRow('c', [
                _m([7]),
                _m([8])
              ]),
            ]),
          ]);
      final pooled = poolComparisons([
        [_table('T', 1)],
        [other],
      ]).single;
      expect(pooled.groups.single.rows.map((r) => r.name), ['a', 'b']);
      expect(pooled.groups.single.rows[0].cells[0]!.sampleMicros, [1, 2]);
    });

    test('no runs give no tables; one run is kept as it is', () {
      expect(poolComparisons([]), isEmpty);
      final alone = poolComparisons([
        [_table('T', 1)]
      ]).single;
      expect(alone.groups.single.rows[0].cells[0]!.sampleMicros, [1, 2]);
    });
  });

  group('SavedRun', () {
    // T: g / a [x, y], g / b [x, skipped]; then a second table titled T.
    final saved = SavedRun([_table('T', 1), _table('T', 100)]);
    const xy = ['x', 'y'];

    test('lacks a cell only when no table, group, row or column has it', () {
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

    test('group: the rows asked for in their order, skipped cells kept', () {
      final g = saved.group('T', 1, 'g', ['b', 'a'], xy, Statistic.trimmedMean);
      expect(g.name, 'g');
      expect(g.baseline, isNull);
      expect(g.rows.map((r) => r.name), ['b', 'a']);
      expect(g.rows[0].cells[0]!.sampleMicros, [103]);
      expect(g.rows[0].cells[1], isNull);
      expect(g.rows[1].cells[0]!.sampleMicros, [100, 101]);
    });

    test('group: summarized again by the statistic asked for', () {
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
            in run.group('T', 0, 'g', ['r', 'bare'], ['x'], Statistic.p10).rows)
          r.cells.single!,
      ];
      expect(cells[0].statistic, Statistic.p10);
      expect(cells[0].roundSizes, [2, 1]);
      expect(cells[0].measuredAt, at);
      // Without samples, as saved.
      expect(cells[1].statistic, Statistic.trimmedMean);
      expect(cells[1].runtimeMicros, 4);
    });

    test('merged: replaces, or pools the new samples first with pool', () {
      final m = _m([50, 51]);
      expect(saved.merged('T', 0, 'g', 'a', 'x', m), same(m));
      final pool = SavedRun([_table('T', 1)], pool: true);
      expect(
          pool.merged('T', 0, 'g', 'a', 'x', m)!.sampleMicros, [50, 51, 1, 2]);
    });

    test('merged: nothing to pool with leaves the new measurement', () {
      final pool = SavedRun([
        _table('T', 1),
        oneColumn('bare', {'r': fixed(1)}),
      ], pool: true);
      final m = _m([50]);
      expect(pool.merged('T', 0, 'g', 'b', 'y', m), same(m)); // skipped
      expect(pool.merged('T', 0, 'g', 'new', 'x', m), same(m)); // absent
      expect(pool.merged('bare', 0, 'g', 'r', 'x', m), same(m)); // no samples
      final bare = fixed(1);
      expect(pool.merged('T', 0, 'g', 'a', 'x', bare), same(bare));
      expect(pool.merged('T', 0, 'g', 'a', 'x', null), isNull);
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
  });

  group('poolComparisons rejection', () {
    test('cells without samples cannot be pooled', () {
      final bare = oneColumn('T', {'a': fixed(1)});
      expect(
          () => poolComparisons([
                [bare],
                [bare],
              ]),
          throwsWith<ArgumentError>('Invalid argument (measurements): '
              "has no samples: Instance of 'Measurement'"));
    });
  });
}
