// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'package:microbench/microbench.dart';
import 'package:microbench/src/observer.dart' show plannedRowsZoneKey;
import 'package:microbench/src/pool.dart'
    show PooledRuns, SavedRun, pooledRunsZoneKey, savedRunZoneKey;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('compareTable', () {
    test('builds and measures every suite lazily, column by column', () async {
      final calls = <String>[];
      final measured = <String>[];
      final table = await compareTable(
        columns: ['small', 'large'],
        suites: sampleSuites(calls),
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
      expect([for (final g in table.suites) g.name], ['Hash', 'Solo']);
      final hash = table.suites.first;
      expect([for (final r in hash.rows) r.name], ['A', 'B', 'C']);
      expect(hash.rows[2].cells.first, isNull);
      expect(hash.rows[2].cells.last!.runtimeMicros, 2);
    });

    test('passes the options to every benchmark', () async {
      final b = FixedBenchmark('A', fixed(1));
      await compareTable(
        columns: ['x'],
        suites: {
          'g': (c) => [b]
        },
        options: tiny,
      );
      expect(b.lastOptions, same(tiny));
    });

    test('streams the same text that render produces', () async {
      final out = StringBuffer();
      final table = await compareTable(
        title: 'Speed',
        columns: ['small', 'large'],
        suites: sampleSuites(),
        out: out,
        renderer: const HtmlRenderer(),
      );
      expect(out.toString(), const HtmlRenderer().render(table));
    });

    test('keeps the given title, headers, metric and baseline', () async {
      final table = await compareTable(
        title: 't',
        columns: ['x'],
        suites: {},
        suiteHeader: 'G',
        rowHeader: 'R',
        metric: Metric.rate,
        baseline: null,
      );
      expect(table.title, 't');
      expect(table.suiteHeader, 'G');
      expect(table.rowHeader, 'R');
      expect(table.metric, same(Metric.rate));
      expect(table.baseline, isNull);
      expect(table.suites, isEmpty);
    });

    test('writes the metric in the units of the settings', () async {
      // 2 us per run over 1000 bytes: 500 MB/s, 4 Gbit/s.
      final bits = StringBuffer();
      final table = await const RunSettings(units: ByteUnits.bits).apply(
          () => compareTable(columns: ['x'], suites: oneRow(2), out: bits));
      expect(bits.toString(), contains('  r  4 Gbit/s [best]'));
      expect(table.metric.name, 'Throughput');
      expect(table.toJson()['metric'], 'Throughput');

      final ns = StringBuffer();
      final runtime = await const RunSettings(timeUnit: TimeUnit.ns).apply(() =>
          compareTable(
              columns: ['x'],
              suites: oneRow(2),
              metric: Metric.runtime,
              out: ns));
      expect(ns.toString(), contains('  r  2000 ns [best]'));
      expect(runtime.toJson()['metric'], 'Runtime');
    });

    test("the run's terminal table goes only to the run's output", () async {
      final run = StringBuffer(),
          mine = StringBuffer(),
          chosen = StringBuffer();
      final settings =
          RunSettings(out: run, renderer: const RichRenderer(color: false));
      await settings.apply(() async {
        await compareTable(columns: ['x'], suites: oneRow(2));
        await compareTable(columns: ['x'], suites: oneRow(2), out: mine);
        await compareTable(
            columns: ['x'],
            suites: oneRow(2),
            out: chosen,
            renderer: const RichRenderer(color: false));
      });
      expect(run.toString(), startsWith('╭'));
      expect(mine.toString(), contains('  r  500 MB/s [best]'));
      expect(chosen.toString(), startsWith('╭'));
      // Other formats of the settings still reach the caller's out.
      final md = StringBuffer();
      await const RunSettings(renderer: MarkdownRenderer()).apply(
          () => compareTable(columns: ['x'], suites: oneRow(2), out: md));
      expect(md.toString(), contains('| r '));
    });

    test('without unit settings, the metric as given', () async {
      final table = await compareTable(columns: ['x'], suites: oneRow(2));
      expect(table.metric, same(Metric.throughput));
    });

    test('records the runtime and the time', () async {
      final t = await compareTable(columns: ['x'], suites: sampleSuites());
      expect(t.environment['runtime'], isIn(['jit', 'aot', 'js', 'wasm']));
      expect(t.environment['time'], isNotNull);
    });

    test('no columns: suites without rows', () async {
      final table = await compareTable(columns: [], suites: sampleSuites());
      expect(table.suites.first.rows, isEmpty);
    });

    test('pools each cell with the runs in its zone', () async {
      final other = Comparison(
          columns: ['c'],
          title: 'T',
          suites: [
            ComparisonSuite('g', [
              ComparisonRow('r', [
                Measurement.fromSamples([100, 200])
              ]),
            ]),
          ]);
      final seen = <Measurement?>[];
      final table = await runZoned(
        () => compareTable(
          title: 'T',
          columns: ['c'],
          suites: {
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
      final g = table.suites[0].rows.single.cells.single!;
      expect(g.sampleMicros, [1, 2, 100, 200]);
      expect(seen.first, same(g));
      // Nothing to pool with: measured alone.
      expect(table.suites[1].rows.single.cells.single!.sampleMicros, [3]);
    });
  });

  group('compareTable under --update', () {
    final old = DateTime.utc(2026);
    Measurement saved(double micros) =>
        Measurement.fromSamples([micros], measuredAt: old);
    // Hash: A [10, 11], B [20, 21], C [skipped, 31]; Solo: X [40, skipped];
    // Old: O [50, 51], which the program no longer has.
    final savedTable = Comparison(title: 'T', columns: [
      'x',
      'y'
    ], suites: [
      ComparisonSuite('Hash', [
        ComparisonRow('A', [saved(10), saved(11)]),
        ComparisonRow('B', [saved(20), saved(21)]),
        ComparisonRow('C', [null, saved(31)]),
      ]),
      ComparisonSuite('Solo', [
        ComparisonRow('X', [saved(40), null]),
      ]),
      ComparisonSuite('Old', [
        ComparisonRow('O', [saved(50), saved(51)]),
      ]),
    ]);

    /// The program: Hash as saved, Solo with rows [solo], then the suites
    /// of [extra]. Every cell measures 1 us, but C in column x and X in
    /// column y are skipped. Each call of a builder goes to [calls].
    Map<String, List<Benchmark> Function(int)> program({
      List<String>? calls,
      List<String> solo = const ['X'],
      Map<String, List<String>> extra = const {},
    }) {
      List<Benchmark> Function(int) rows(String suite, List<String> names) =>
          (c) {
            calls?.add('$suite $c');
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

    /// Table T of [suites], measured with [run] as the saved run.
    Future<Comparison> update(
      SavedRun run,
      Map<String, List<Benchmark> Function(int)> suites, {
      String? filter,
      StringSink? out,
      MeasureOptions options = single,
    }) =>
        RunSettings(filter: filter == null ? null : RegExp(filter))
            .apply(() => runZoned(
                  () => compareTable(
                      title: 'T',
                      columns: ['x', 'y'],
                      suites: suites,
                      options: options,
                      out: out),
                  zoneValues: {savedRunZoneKey: run},
                ));

    List<double>? samples(Comparison t, int suite, int row, int column) =>
        t.suites[suite].rows[row].cells[column]?.sampleMicros;

    test('the filter measures whole suites; the others keep their cells',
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
      expect(t.suites.map((g) => g.name), ['Hash', 'Solo']);
      final hash = t.suites[0];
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
      final solo = t.suites[1].rows.single.cells;
      expect(solo[0]!.sampleMicros, [40]);
      expect(solo[0]!.measuredAt, old);
      expect(solo[1], isNull);
      expect(out.toString(), const TextRenderer().render(t));
    });

    test('without a filter, measures the suites that lack a cell', () async {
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
      expect(t.suites.map((g) => g.name), ['Hash', 'Solo', 'New']);
      expect(samples(t, 0, 0, 0), [10]);
      expect(samples(t, 0, 2, 0), isNull);
      // Summarized by this run's statistic.
      expect(t.suites[0].rows[0].cells[0]!.statistic, Statistic.p10);
      expect(samples(t, 1, 0, 0), [1]);
      expect(samples(t, 1, 1, 1), [1]);
      expect(samples(t, 2, 0, 0), [1]);
    });

    test('for another process: only the suites measured', () async {
      final t = await update(
          SavedRun([savedTable], keepSaved: false), program(),
          filter: 'Solo');
      expect(t.suites.map((g) => g.name), ['Solo']);
      expect(samples(t, 0, 0, 0), [1]);
    });

    test('counts only the cells of the suites measured again', () async {
      var cells = 0;
      await runZoned(
        () => compareTable(
            title: 'T', columns: ['x', 'y'], suites: program(solo: ['X', 'Y'])),
        zoneValues: {
          plannedRowsZoneKey:
              (String? title, String suite, List<String> rows, int columns) =>
                  cells += rows.length * columns,
          savedRunZoneKey: SavedRun([savedTable]),
        },
      );
      expect(cells, 4);
    });
  });

  group('compareTable rejection', () {
    test('columns with different row counts', () async {
      await expectLater(
        compareTable(
          columns: ['a', 'b'],
          suites: {
            'g': (c) => [
                  for (var i = 0; i <= c; i++) FixedBenchmark('$i', fixed(1)),
                ],
          },
        ),
        throwsWith<ArgumentError>('Invalid argument(s) (suites): '
            'Suite "g" has 2 benchmarks in column 1 but 1 in column 0'),
      );
    });
  });
}
