// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  test('filters preserve each group baseline through JSON', () async {
    final table = await BenchmarkSettings(filter: RegExp('B|C')).apply(
      () => runComparison(
          columns: ['x'],
          baseline: 1,
          groups: {
            'one': (_) => [
                  for (final n in ['A', 'B', 'C'])
                    FixedBenchmark(n, fixed(n == 'B' ? 2 : 1))
                ],
            'two': (_) => [
                  for (final n in ['B', 'A', 'C']) FixedBenchmark(n, fixed(1))
                ],
          }),
    );
    final pretty = const JsonEncoder.withIndent('  ').convert(table.toJson());
    final compact = jsonEncode(table.toJson());
    for (final parsed in [
      table,
      ...parseComparisons(pretty),
      ...parseComparisons(compact),
      ...parseComparisons('$compact\n$compact')
    ]) {
      expect(parsed.cell(parsed.groups.first, 0, 0).isBaseline, isTrue);
      expect(parsed.cell(parsed.groups.first, 1, 0).ratio, 2);
      for (var row = 0; row < 2; row++) {
        final cell = parsed.cell(parsed.groups.last, row, 0);
        expect(cell.isBaseline, isFalse);
        expect(cell.ratio, isNull);
      }
    }
  });
  test('parseComparisons rejects JSON that is not tables', () {
    String table(Object? groups) => jsonEncode({
          'metric': 'Rate',
          'columns': ['x'],
          'groupHeader': 'G',
          'rowHeader': 'R',
          'groups': groups,
        });
    final measurement = fixed(1).toJson();
    expect(parseComparisons(table([])).single.groups, isEmpty);
    for (final bad in [
      '{"metric": "Rate"}', // not a table
      '[1]', // not an object
      table([
        {'name': 1}
      ]), // not a group
      table([
        {'name': 'g', 'rows': 1}
      ]),
      table([
        {
          'name': 'g',
          'rows': [
            {'name': 'r'}
          ]
        }
      ]), // not a row
      // A cell saved by 0.4.0, which counted runs as `rounds`.
      table([
        {
          'name': 'g',
          'rows': [
            {
              'name': 'r',
              'cells': [
                {...measurement..remove('runs'), 'rounds': 1}
              ]
            }
          ]
        }
      ]),
    ]) {
      expect(() => parseComparisons(bad), throwsFormatException, reason: bad);
    }
  });

  group('runComparison', () {
    test('measures every group lazily, in order', () async {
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

    test('passes options to every benchmark', () async {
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

    test('keeps the given headers, metric and baseline', () async {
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

    test('no columns gives empty groups', () async {
      final table = await runComparison(columns: [], groups: sampleGroups());
      expect(table.groups.first.rows, isEmpty);
    });

    test('rejects columns with different row counts', () async {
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

  group('Comparison.cell', () {
    late Comparison table;
    setUpAll(() async {
      table = await runComparison(
        columns: ['small', 'large'],
        groups: sampleGroups(),
      );
    });

    test('ranks within the group and column', () {
      final hash = table.groups.first;
      final a = table.cell(hash, 0, 0);
      expect(a.isBaseline, isTrue);
      expect(a.isBest, isTrue);
      expect(a.ratio, isNull);
      expect(a.fraction, 1);
      final b = table.cell(hash, 1, 0);
      expect(b.isBest, isFalse);
      expect(b.ratio, 0.5);
      expect(b.fraction, 0.5);
      final c = table.cell(hash, 2, 0);
      expect(c.isSkipped, isTrue);
      expect(c.isBest, isFalse);
      expect(c.score, 0);
      expect(c.ratio, isNull);
      expect(table.cell(hash, 1, 1).ratio, 4);
    });

    Comparison withBaseline(int? baseline, [Metric? metric]) => Comparison(
          columns: table.columns,
          groups: table.groups,
          baseline: baseline,
          metric: metric ?? Metric.throughput,
        );

    test('no ratios without a baseline', () {
      final t = withBaseline(null);
      expect(t.cell(t.groups.first, 1, 0).ratio, isNull);
      expect(t.cell(t.groups.first, 0, 0).isBaseline, isFalse);
    });

    test('no ratios when the baseline row is missing', () {
      final t = withBaseline(5);
      expect(t.cell(t.groups.first, 1, 0).ratio, isNull);
    });

    test('no ratios against a skipped baseline cell', () {
      final t = withBaseline(2);
      expect(t.cell(t.groups.first, 1, 0).ratio, isNull);
      expect(t.cell(t.groups.first, 1, 1).ratio, 2);
    });

    test('no ratios against a zero baseline score', () {
      final zero = Metric(name: 'zero', score: (m) => 0, format: (m) => '0');
      final t = withBaseline(0, zero);
      final cell = t.cell(t.groups.first, 1, 0);
      expect(cell.ratio, isNull);
      expect(cell.best, 0);
      expect(cell.fraction, 0);
      expect(cell.isBest, isTrue);
    });
  });

  test('toJson', () async {
    final table = await runComparison(
      title: 'Speed',
      columns: ['small', 'large'],
      groups: sampleGroups(),
    );
    final json = table.toJson();
    expect(json['title'], 'Speed');
    expect(json['metric'], 'Throughput');
    expect(json['groupHeader'], 'Benchmark');
    expect(json['rowHeader'], 'Variant');
    expect(json['baseline'], 0);
    expect(json['columns'], ['small', 'large']);
    final groups = json['groups']! as List<Object?>;
    final hash = groups.first! as Map<String, Object?>;
    expect(hash['name'], 'Hash');
    final rows = hash['rows']! as List<Object?>;
    final c = rows[2]! as Map<String, Object?>;
    expect(c['name'], 'C');
    final cells = c['cells']! as List<Object?>;
    expect(cells.first, isNull);
    expect(cells.last, fixed(2).toJson());
  });
  test('an infinite best score gives full and empty bars', () {
    final t = Comparison(columns: [
      'x'
    ], groups: [
      ComparisonGroup('g', [
        ComparisonRow('instant', [fixed(0, size: 8)]),
        ComparisonRow('slow', [fixed(1, size: 8)]),
      ]),
    ]);
    final g = t.groups.single;
    expect(t.cell(g, 0, 0).fraction, 1);
    expect(t.cell(g, 1, 0).fraction, 0);
    expect(const MarkdownTableRenderer().render(t), contains('Infinity'));
  });
}
