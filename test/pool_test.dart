// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/pool.dart';
import 'package:test/test.dart';

import 'utils.dart';

Measurement _m(List<double> samples) => Measurement.fromSamples(samples);

/// A table titled [title] with group `g` and rows `a` (in both columns) and
/// `b` (skipped in the second).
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
      final pooled = poolComparisons([
        [_table('T', 1)],
        [_table('T', 10)],
        [_table('T', 20)],
      ]);
      final t = pooled.single;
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

    test('one run or none', () {
      expect(poolComparisons([]), isEmpty);
      final alone = poolComparisons([
        [_table('T', 1)]
      ]).single;
      expect(alone.groups.single.rows[0].cells[0]!.sampleMicros, [1, 2]);
    });

    test('needs samples to pool', () {
      final bare = Comparison(
          columns: ['x'],
          title: 'T',
          groups: [
            ComparisonGroup('g', [
              ComparisonRow('a', [fixed(1)]),
            ]),
          ]);
      expect(
          () => poolComparisons([
                [bare],
                [bare],
              ]),
          throwsArgumentError);
    });
  });

  test('runComparison pools with the runs in its zone', () async {
    final other = Comparison(
        columns: ['c'],
        title: 'T',
        groups: [
          ComparisonGroup('g', [
            ComparisonRow('r', [
              _m([100, 200])
            ]),
          ]),
        ]);
    final seen = <Measurement?>[];
    final table = await runZoned(
      () => runComparison(
        title: 'T',
        columns: ['c'],
        groups: {
          'g': (_) => [
                FixedBenchmark('r', _m([1, 2]))
              ],
          'h': (_) => [
                FixedBenchmark('r', _m([3]))
              ],
        },
        onMeasure: (_, __, ___, m) => seen.add(m),
      ),
      zoneValues: {
        pooledRunsZoneKey: PooledRuns([
          [other]
        ]),
      },
    );
    final g = table.groups[0].rows.single.cells.single!;
    expect(g.sampleMicros, [1, 2, 100, 200]);
    expect(seen.first, same(g));
    // Nothing to pool with: measured alone.
    expect(table.groups[1].rows.single.cells.single!.sampleMicros, [3]);
  });

  test('on the web, --processes measures in one process', () async {
    final printed = <String>[];
    var ran = 0;
    await runZoned(
      () => runMain(['--processes=2'], () => ran++),
      zoneSpecification: ZoneSpecification(
        print: (_, __, ___, line) => printed.add(line),
      ),
    );
    expect(ran, 1);
    expect(
        printed,
        contains(
            '--processes needs a native runtime; measuring in one process.'));
    // The --thorough default of 3 is silent.
    printed.clear();
    await runZoned(
      () => runMain(['--thorough'], () => ran++),
      zoneSpecification: ZoneSpecification(
        print: (_, __, ___, line) => printed.add(line),
      ),
    );
    expect(ran, 2);
    expect(printed, isEmpty);
  }, testOn: '!vm');
}
