// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/observer.dart' show cellCountZoneKey;
import 'package:microbench/src/pool.dart'
    show PooledRuns, SavedRun, pooledRunsZoneKey, savedRunZoneKey;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('runComparison', () {
    test('builds and measures every group lazily, column by column', () async {
      final calls = <String>[];
      final measured = <String>[];
      final table = await runComparison(
        columns: ['small', 'large'],
        groups: sampleGroups(calls),
        options: single,
        onMeasure: (g, b, c, m) =>
            measured.add('$g/${b.name}/$c/${m == null ? '-' : 'ok'}'),
      );
      expect(calls, ['Hash 0', 'Hash 1', 'Solo 0', 'Solo 1']);
      expect(measured, [
        'Hash/A/0/ok',
        'Hash/B/0/ok',
        'Hash/C/0/-',
        'Hash/A/1/ok',
        'Hash/B/1/ok',
        'Hash/C/1/ok',
        'Solo/X/0/ok',
        'Solo/X/1/-',
      ]);
      expect([for (final g in table.groups) g.name], ['Hash', 'Solo']);
      final hash = table.groups.first;
      expect([for (final r in hash.rows) r.name], ['A', 'B', 'C']);
      expect(hash.rows[2].cells.first, isNull);
      expect(hash.rows[2].cells.last!.runtimeMicros, 2);
    });

    test('passes the options to every benchmark', () async {
      final b = FixedBenchmark('A', fixed(1));
      await runComparison(
        columns: ['x'],
        groups: {
          'g': (c) => [b]
        },
        options: tiny,
      );
      expect(b.lastOptions, same(tiny));
    });

    test('streams the same text that render produces', () async {
      final out = StringBuffer();
      final table = await runComparison(
        title: 'Speed',
        columns: ['small', 'large'],
        groups: sampleGroups(),
        out: out,
        renderer: const HtmlTableRenderer(),
      );
      expect(out.toString(), const HtmlTableRenderer().render(table));
    });

    test('keeps the given title, headers, metric and baseline', () async {
      final table = await runComparison(
        title: 't',
        columns: ['x'],
        groups: {},
        groupHeader: 'G',
        rowHeader: 'R',
        metric: Metric.rate,
        baseline: null,
      );
      expect(table.title, 't');
      expect(table.groupHeader, 'G');
      expect(table.rowHeader, 'R');
      expect(table.metric, same(Metric.rate));
      expect(table.baseline, isNull);
      expect(table.groups, isEmpty);
    });

    test('records the runtime and the time', () async {
      final t = await runComparison(columns: ['x'], groups: sampleGroups());
      expect(t.environment['runtime'], isIn(['jit', 'aot', 'js', 'wasm']));
      expect(t.environment['time'], isNotNull);
    });

    test('no columns: groups without rows', () async {
      final table = await runComparison(columns: [], groups: sampleGroups());
      expect(table.groups.first.rows, isEmpty);
    });

    test('pools each cell with the runs in its zone', () async {
      final other = Comparison(
          columns: ['c'],
          title: 'T',
          groups: [
            ComparisonGroup('g', [
              ComparisonRow('r', [
                Measurement.fromSamples([100, 200])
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
                  FixedBenchmark('r', Measurement.fromSamples([1, 2]))
                ],
            'h': (_) => [
                  FixedBenchmark('r', Measurement.fromSamples([3]))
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
  });

  group('runComparison under --update', () {
    final old = DateTime.utc(2026);
    Measurement saved(double micros) =>
        Measurement.fromSamples([micros], measuredAt: old);
    // Hash: A [10, 11], B [20, 21], C [skipped, 31]; Solo: X [40, skipped];
    // Old: O [50, 51], which the program no longer has.
    final savedTable = Comparison(title: 'T', columns: [
      'x',
      'y'
    ], groups: [
      ComparisonGroup('Hash', [
        ComparisonRow('A', [saved(10), saved(11)]),
        ComparisonRow('B', [saved(20), saved(21)]),
        ComparisonRow('C', [null, saved(31)]),
      ]),
      ComparisonGroup('Solo', [
        ComparisonRow('X', [saved(40), null]),
      ]),
      ComparisonGroup('Old', [
        ComparisonRow('O', [saved(50), saved(51)]),
      ]),
    ]);

    /// The program: Hash as saved, Solo with rows [solo], then the groups
    /// of [extra]. Every cell measures 1 us, but C in column x and X in
    /// column y are skipped. Each call of a builder goes to [calls].
    Map<String, List<Benchmark> Function(int)> program({
      List<String>? calls,
      List<String> solo = const ['X'],
      Map<String, List<String>> extra = const {},
    }) {
      List<Benchmark> Function(int) rows(String group, List<String> names) =>
          (c) {
            calls?.add('$group $c');
            return [
              for (final n in names)
                (n, c) == ('C', 0) || (n, c) == ('X', 1)
                    ? SkippedBenchmark(n)
                    : FixedBenchmark(n, Measurement.fromSamples([1])),
            ];
          };
      return {
        'Hash': rows('Hash', ['A', 'B', 'C']),
        'Solo': rows('Solo', solo),
        for (final e in extra.entries) e.key: rows(e.key, e.value),
      };
    }

    /// Table T of [groups], measured with [run] as the saved run.
    Future<Comparison> update(
      SavedRun run,
      Map<String, List<Benchmark> Function(int)> groups, {
      String? filter,
      StringSink? out,
      BenchmarkOptions options = single,
    }) =>
        BenchmarkSettings(filter: filter == null ? null : RegExp(filter))
            .apply(() => runZoned(
                  () => runComparison(
                      title: 'T',
                      columns: ['x', 'y'],
                      groups: groups,
                      options: options,
                      out: out),
                  zoneValues: {savedRunZoneKey: run},
                ));

    List<double>? samples(Comparison t, int group, int row, int column) =>
        t.groups[group].rows[row].cells[column]?.sampleMicros;

    test('the filter measures whole groups; the others keep their cells',
        () async {
      final calls = <String>[];
      final run = SavedRun([savedTable]);
      final out = StringBuffer();
      final t = await update(run, program(calls: calls),
          filter: 'Hash / B', out: out);
      // Solo builds column x only, for its row names.
      expect(calls, ['Hash 0', 'Hash 1', 'Solo 0']);
      expect(run.measuredCells, 6);
      // Old is gone: the program no longer has it.
      expect(t.groups.map((g) => g.name), ['Hash', 'Solo']);
      final hash = t.groups[0];
      expect(hash.rows.map((r) => r.name), ['A', 'B', 'C']);
      expect(hash.baseline, isNull);
      expect([
        for (final r in hash.rows) [for (final m in r.cells) m?.sampleMicros]
      ], [
        [
          [1],
          [1]
        ],
        [
          [1],
          [1]
        ],
        [
          null,
          [1]
        ],
      ]);
      final measured = hash.rows[0].cells[0]!.measuredAt!;
      expect(measured.isUtc, true);
      expect(measured.isAfter(old), true);
      final solo = t.groups[1].rows.single.cells;
      expect(solo[0]!.sampleMicros, [40]);
      expect(solo[0]!.measuredAt, old);
      expect(solo[1], isNull);
      expect(out.toString(), const MarkdownTableRenderer().render(t));
    });

    test('without a filter, measures the groups that lack a cell', () async {
      final calls = <String>[];
      final run = SavedRun([savedTable]);
      final t = await update(
          run,
          program(calls: calls, solo: [
            'X',
            'Y'
          ], extra: {
            'New': ['N']
          }),
          options: single.copyWith(statistic: Statistic.p10));
      // Hash's skipped cell counts as saved; Solo lacks Y; New is new.
      expect(calls, ['Hash 0', 'Solo 0', 'Solo 1', 'New 0', 'New 1']);
      expect(run.measuredCells, 6);
      expect(t.groups.map((g) => g.name), ['Hash', 'Solo', 'New']);
      expect(samples(t, 0, 0, 0), [10]);
      expect(samples(t, 0, 2, 0), isNull);
      // Summarized by this run's statistic.
      expect(t.groups[0].rows[0].cells[0]!.statistic, Statistic.p10);
      expect(samples(t, 1, 0, 0), [1]);
      expect(samples(t, 1, 1, 1), [1]);
      expect(samples(t, 2, 0, 0), [1]);
    });

    test('with pool, a group measured again pools with the saved samples',
        () async {
      final t = await update(SavedRun([savedTable], pool: true), program(),
          filter: 'Solo');
      expect(samples(t, 1, 0, 0), [1, 40]);
      expect(samples(t, 1, 0, 1), isNull);
      expect(samples(t, 0, 0, 0), [10]);
    });

    test('for another process: only the groups measured, not merged', () async {
      final t = await update(
          SavedRun([savedTable], pool: true, keepSaved: false), program(),
          filter: 'Solo');
      expect(t.groups.map((g) => g.name), ['Solo']);
      expect(samples(t, 0, 0, 0), [1]);
    });

    test('counts only the cells of the groups measured again', () async {
      var cells = 0;
      await runZoned(
        () => runComparison(
            title: 'T', columns: ['x', 'y'], groups: program(solo: ['X', 'Y'])),
        zoneValues: {
          cellCountZoneKey: (int n) => cells += n,
          savedRunZoneKey: SavedRun([savedTable]),
        },
      );
      expect(cells, 4);
    });
  });

  group('runComparison rejection', () {
    test('columns with different row counts', () async {
      await expectLater(
        runComparison(
          columns: ['a', 'b'],
          groups: {
            'g': (c) => [
                  for (var i = 0; i <= c; i++) FixedBenchmark('$i', fixed(1)),
                ],
          },
        ),
        throwsWith<ArgumentError>('Invalid argument(s) (groups): '
            'Group "g" has 2 benchmarks in column 1 but 1 in column 0'),
      );
    });
  });
}
