// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/pool.dart' show PooledRuns, pooledRunsZoneKey;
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
        throwsArgumentError,
      );
    });
  });
}
