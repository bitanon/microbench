// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

/// Summarized by the 10th percentile, so the rendered times below are the
/// lowest sample of each row.
Measurement sampled(List<double> micros, {int size = 1000}) =>
    Measurement.fromSamples(micros, size: size, statistic: Statistic.p10);

/// A: base; B: same distribution as A; C: clearly faster than A.
Comparison sampleTable({double? alpha = 0.05}) => Comparison(
      title: 'T',
      columns: ['x'],
      alpha: alpha,
      groups: [
        ComparisonGroup('g', [
          ComparisonRow('A', [
            sampled([10, 11, 12, 13, 14])
          ]),
          ComparisonRow('B', [
            sampled([10, 11, 12, 13, 14])
          ]),
          ComparisonRow('C', [
            sampled([1, 1.1, 1.2, 1.3, 1.4])
          ]),
        ]),
      ],
    );

void main() {
  group('Measurement samples', () {
    test('fromSamples keeps the samples in the order measured', () {
      final m = sampled([3, 1, 2]);
      expect(m.sampleMicros, [3, 1, 2]);
      expect(() => m.sampleMicros.add(4), throwsUnsupportedError);
    });
    test('mean, standard deviation and CV', () {
      final m = sampled([2, 4, 4, 4, 5, 5, 7, 9]);
      expect(m.meanMicros, 5);
      expect(m.stdDevMicros, closeTo(2.138, 1e-3)); // sample stddev
      expect(m.cv, closeTo(0.4276, 1e-4));
    });
    test('without samples', () {
      final m = fixed(3);
      expect(m.sampleMicros, isEmpty);
      expect(m.meanMicros, 3);
      expect(m.stdDevMicros, 0);
      expect(m.cv, 0);
      expect(fixed(0).cv, 0);
    });
    test('JSON keeps the samples, and reads JSON without them', () {
      final m = sampled([1, 2, 3]);
      expect(Measurement.fromJson(m.toJson()).sampleMicros, [1, 2, 3]);
      final json = fixed(1).toJson()..remove('sampleMicros');
      expect(Measurement.fromJson(json).sampleMicros, isEmpty);
    });
  });

  group('cell significance', () {
    test('a difference that is not significant is similar', () {
      final t = sampleTable();
      final b = t.cell(t.groups.single, 1, 0);
      expect(b.ratio, 1);
      expect(b.pValue, 1);
      expect(b.isSimilar, isTrue);
      final c = t.cell(t.groups.single, 2, 0);
      expect(c.pValue, lessThan(0.05));
      expect(c.isSimilar, isFalse);
    });
    test('no testing without alpha', () {
      final t = sampleTable(alpha: null);
      final b = t.cell(t.groups.single, 1, 0);
      expect(b.pValue, 1);
      expect(b.isSimilar, isFalse);
    });
    test('renderers mark similar cells', () {
      final t = sampleTable();
      // 10 us per run, from one process: no confidence margin.
      expect(const MarkdownTableRenderer().render(t),
          contains('| B | `██░░░░░░░░░░░░░░` <br> 800 Mbps 〰️ |'));
      expect(const HtmlTableRenderer().render(t),
          contains('800 Mbps &#12336;&#65039;'));
      expect(
          const TextTableRenderer().render(t), contains('800 Mbps (≈ same)'));
    });
  });

  group('warnings', () {
    test('a run under 1 ns', () {
      final t = Comparison(columns: [
        'x'
      ], groups: [
        ComparisonGroup('g', [
          ComparisonRow('fast', [fixed(0.0005)])
        ]),
      ]);
      expect(t.warnings, [
        '"g / fast" takes 0.5 ns per run in "x": its work may have been '
            'optimized away. Return the result from run().',
      ]);
    });
    test('time that does not grow with size', () {
      final t = Comparison(columns: [
        'small',
        'large',
        'skipped',
      ], groups: [
        ComparisonGroup('g', [
          ComparisonRow('flat', [
            fixed(10, size: 10),
            fixed(11, size: 1000),
            null,
          ]),
          ComparisonRow('ok', [
            fixed(10, size: 10),
            fixed(500, size: 1000),
            null,
          ]),
          ComparisonRow('sizeless', [
            fixed(10, size: 0),
            fixed(10, size: 0),
            null,
          ]),
        ]),
      ]);
      expect(t.warnings, [
        '"g / flat" takes about as long for size 1000 as for size 10: check '
            'that run() processes its whole input.',
      ]);
    });
    test('renderers list warnings unless told not to', () {
      final t = Comparison(columns: [
        'x'
      ], groups: [
        ComparisonGroup('g', [
          ComparisonRow('fast', [fixed(0.0005)])
        ]),
      ]);
      final w = t.warnings.single;
      expect(const HtmlTableRenderer().footer(t),
          '</tbody>\n</table>\n\n> **Warning:** $w\n\n');
      expect(
          const MarkdownTableRenderer().footer(t), '\n> **Warning:** $w\n\n');
      expect(const TextTableRenderer().footer(t), 'Warning: $w\n\n');
      expect(const HtmlTableRenderer(showWarnings: false).footer(t),
          '</tbody>\n</table>\n\n');
      expect(const MarkdownTableRenderer(showWarnings: false).footer(t), '\n');
      expect(const TextTableRenderer(showWarnings: false).footer(t), '');
    });
  });

  group('JSON', () {
    test('JsonTableRenderer writes one line per table', () {
      final t = sampleTable();
      const r = JsonTableRenderer();
      expect(r.header(t), '');
      expect(r.group(t, t.groups.single), '');
      final text = r.render(t);
      expect(text, endsWith('}\n'));
      expect(text.trim(), isNot(contains('\n')));
      expect(jsonDecode(text), t.toJson());
    });

    test('Comparison.fromJson round trip', () async {
      final t = await runComparison(
        title: 'Speed',
        columns: ['small', 'large'],
        groups: sampleGroups(),
        metric: Metric.perSecond('chars'),
        alpha: 0.01,
      );
      final back = Comparison.fromJson(
          jsonDecode(jsonEncode(t.toJson())) as Map<String, Object?>);
      expect(back.toJson(), t.toJson());
      expect(back.metric.name, 'chars/s');
      expect(back.environment['runtime'], t.environment['runtime']);
    });

    test('fromJson with an unknown metric and no optional fields', () {
      final t = Comparison.fromJson({
        'metric': 'Custom',
        'groupHeader': 'G',
        'rowHeader': 'R',
        'columns': ['x'],
        'groups': [
          {
            'name': 'g',
            'rows': [
              {
                'name': 'r',
                'cells': [fixed(2).toJson()],
              },
            ],
          },
        ],
      });
      expect(t.title, isNull);
      expect(t.baseline, isNull);
      expect(t.alpha, isNull);
      expect(t.environment, isEmpty);
      final m = t.groups.single.rows.single.cells.single!;
      expect(t.metric.name, 'Custom');
      expect(t.metric.score(m), m.rate);
      expect(t.metric.format(m), '2 us');
    });

    test('Metric.byName', () {
      expect(Metric.byName('Throughput'), same(Metric.throughput));
      expect(Metric.byName('Rate'), same(Metric.rate));
      expect(Metric.byName('Runtime'), same(Metric.runtime));
      expect(Metric.byName('items/s')!.name, 'items/s');
      expect(Metric.byName('other'), isNull);
    });

    test('parseComparisons: lines, array, single, empty', () {
      final one = jsonEncode(sampleTable().toJson());
      expect(parseComparisons('$one\n\n$one\n'), hasLength(2));
      expect(parseComparisons('[$one, $one]'), hasLength(2));
      expect(parseComparisons(one).single.title, 'T');
      expect(parseComparisons('  \n'), isEmpty);
      expect(() => parseComparisons('{'), throwsFormatException);
    });
  });

  group('runComparison and settings', () {
    test('records the environment', () async {
      final t = await runComparison(columns: ['x'], groups: sampleGroups());
      expect(t.environment['runtime'], isIn(['jit', 'aot', 'js', 'wasm']));
      expect(t.environment['time'], isNotNull);
    });

    test('settings fill in arguments, filter rows and get the table', () async {
      final out = StringBuffer();
      final seen = <Comparison>[];
      final table = await BenchmarkSettings(
        options: single,
        filter: RegExp('T / Hash / [AB]'),
        renderer: const TextTableRenderer(),
        out: out,
        onComparison: seen.add,
      ).apply(() => runComparison(
            title: 'T',
            columns: ['small', 'large'],
            groups: sampleGroups(),
          ));
      expect(seen.single, same(table));
      expect(table.groups, hasLength(1)); // Solo filtered out entirely
      expect([for (final r in table.groups.single.rows) r.name], ['A', 'B']);
      expect(out.toString(), startsWith('T\n=\n\n'));
    });

    test('settings verify', () async {
      await expectLater(
        const BenchmarkSettings(verify: true, options: single)
            .apply(() => runComparison(columns: [
                  'x'
                ], groups: {
                  'g': (c) => [
                        SyncBenchmark.from('a', () => 1),
                        SyncBenchmark.from('b', () => 2),
                      ],
                })),
        throwsA(isA<OutputMismatchError>()),
      );
    });

    test('includes without a title', () {
      final s = BenchmarkSettings(filter: RegExp(r'^g / r$'));
      expect(s.includes(null, 'g', 'r'), isTrue);
      expect(s.includes('t', 'g', 'r'), isFalse);
      expect(const BenchmarkSettings().includes('t', 'g', 'r'), isTrue);
    });

    test('current is the default outside apply', () {
      expect(BenchmarkSettings.current.options, isNull);
      expect(BenchmarkSettings.current.verify, isFalse);
    });
  });
}
