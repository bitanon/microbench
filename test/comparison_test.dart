// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// A: base; B: same distribution as A; C: clearly faster than A.
Comparison significanceTable({double? alpha = 0.05}) => Comparison(
      title: 'T',
      columns: ['x'],
      alpha: alpha,
      suites: [
        ComparisonSuite('g', [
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
  late Comparison table;
  setUpAll(() async {
    table = await compareTable(
      columns: ['small', 'large'],
      suites: sampleSuites(),
    );
  });

  Comparison withBaseline(int? baseline, [Metric? metric]) => Comparison(
        columns: table.columns,
        suites: table.suites,
        baseline: baseline,
        metric: metric ?? Metric.throughput,
      );

  group('Comparison.cell ranking', () {
    test('the baseline row is best when fastest, with no ratio', () {
      final a = table.cell(table.suites.first, 0, 0);
      expect(a.isBaseline, isTrue);
      expect(a.isBest, isTrue);
      expect(a.ratio, isNull);
      expect(a.fraction, 1);
    });

    test('other rows get a ratio to the baseline and a bar fraction', () {
      final hash = table.suites.first;
      final b = table.cell(hash, 1, 0);
      expect(b.isBest, isFalse);
      expect(b.ratio, 0.5);
      expect(b.fraction, 0.5);
      expect(table.cell(hash, 1, 1).ratio, 4);
    });

    test('a skipped cell scores 0, is never best and has no ratio', () {
      final c = table.cell(table.suites.first, 2, 0);
      expect(c.isSkipped, isTrue);
      expect(c.isBest, isFalse);
      expect(c.score, 0);
      expect(c.ratio, isNull);
    });
  });

  group('Comparison.cell rare branches', () {
    test('no ratios without a baseline', () {
      final t = withBaseline(null);
      expect(t.cell(t.suites.first, 1, 0).ratio, isNull);
      expect(t.cell(t.suites.first, 0, 0).isBaseline, isFalse);
    });

    test('no ratios when the baseline row is missing', () {
      final t = withBaseline(5);
      expect(t.cell(t.suites.first, 1, 0).ratio, isNull);
    });

    test('no ratios against a skipped baseline cell', () {
      final t = withBaseline(2);
      expect(t.cell(t.suites.first, 1, 0).ratio, isNull);
      expect(t.cell(t.suites.first, 1, 1).ratio, 2);
    });

    test('no ratios against a zero baseline score', () {
      final zero = Metric(name: 'zero', score: (m) => 0, format: (m) => '0');
      final t = withBaseline(0, zero);
      final cell = t.cell(t.suites.first, 1, 0);
      expect(cell.ratio, isNull);
      expect(cell.best, 0);
      expect(cell.fraction, 0);
      expect(cell.isBest, isTrue);
    });

    test('an infinite best score gives full and empty bars', () {
      final t = Comparison(columns: [
        'x'
      ], suites: [
        ComparisonSuite('g', [
          ComparisonRow('instant', [fixed(0, size: 8)]),
          ComparisonRow('slow', [fixed(1, size: 8)]),
        ]),
      ]);
      final g = t.suites.single;
      expect(t.cell(g, 0, 0).fraction, 1);
      expect(t.cell(g, 1, 0).fraction, 0);
    });
  });

  group('significance', () {
    test('a difference that is not significant is similar', () {
      final t = significanceTable();
      final b = t.cell(t.suites.single, 1, 0);
      expect(b.ratio, 1);
      expect(b.pValue, 1);
      expect(b.isSimilar, isTrue);
    });

    test('a significant difference is not similar', () {
      final t = significanceTable();
      final c = t.cell(t.suites.single, 2, 0);
      expect(c.pValue, lessThan(0.05));
      expect(c.isSimilar, isFalse);
    });

    test('no testing without alpha', () {
      final t = significanceTable(alpha: null);
      final b = t.cell(t.suites.single, 1, 0);
      expect(b.pValue, 1);
      expect(b.isSimilar, isFalse);
    });
  });

  group('warnings', () {
    test('a run under 1 ns may have been optimized away', () {
      final t = oneColumn(null, {'fast': fixed(0.0005)});
      expect(t.warnings, [
        '"g / fast" takes 0.5 ns per run in "x": its work may have been '
            'optimized away. Return the result from run().',
      ]);
    });

    test('a time that does not grow with the size', () {
      final t = Comparison(columns: [
        'small',
        'large',
        'skipped',
      ], suites: [
        ComparisonSuite('g', [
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
  });

  group('warnings of the machine', () {
    Measurement timed(double micros, {int runs = 1000, double deviation = 0}) =>
        Measurement(
          runtimeMicros: micros,
          bestMicros: micros,
          worstMicros: micros,
          deviationMicros: deviation,
          runs: runs,
          samples: 1,
        );

    Comparison table(Measurement m, [String? timer]) => Comparison(
          columns: ['x'],
          environment: {if (timer != null) 'timer': timer},
          suites: [
            ComparisonSuite('g', [
              ComparisonRow('r', [m])
            ]),
          ],
        );

    test('batches that varied by more than 10% mean a busy machine', () {
      expect(table(timed(10, deviation: 2)).warnings, [
        '"g / r" varied by ±20% between batches in "x": the machine was '
            'busy. Close other programs and run again.',
      ]);
      expect(table(timed(10, deviation: 1)).warnings, isEmpty);
    });

    test('a batch under 100 steps of the timer may be off', () {
      expect(table(timed(0.01, runs: 100), '100 ns').warnings, [
        '"g / r" was timed in batches of 1 µs in "x", but the timer moves '
            'in steps of 100 ns, so its time may be off by up to 10%. '
            'Measure longer batches (MeasureOptions.batchTarget).',
      ]);
    });

    test('a batch of 100 steps of the timer or more is fine', () {
      expect(table(timed(0.01, runs: 1000), '100 ns').warnings, isEmpty);
    });

    test('no timer, or one it cannot read, gives no timer warning', () {
      expect(table(timed(0.01, runs: 100)).warnings, isEmpty);
      expect(table(timed(0.01, runs: 100), 'fast').warnings, isEmpty);
    });

    test('one warning per cell: the busy machine first', () {
      expect(
        table(timed(0.01, runs: 100, deviation: 0.005), '100 ns').warnings,
        [contains('the machine was busy')],
      );
    });
  });

  group('notes', () {
    test('a run on the JIT and with asserts on is not a release build', () {
      final t = Comparison(
        columns: const [],
        environment: const {'runtime': 'jit', 'asserts': 'on'},
      );
      expect(t.notes, [
        'Ran on the JIT, as debug builds do. Release builds are compiled '
            'ahead of time and can rank code differently: measure them with '
            'dart run microbench --target=aot.',
        'Ran with asserts on, as in a debug build. Asserts slow code down, '
            'and release builds leave them out.',
      ]);
      expect(t.warnings, isEmpty);
    });

    test('a release build, or an unknown one, has none', () {
      expect(
        Comparison(
          columns: const [],
          environment: const {'runtime': 'aot', 'asserts': 'off'},
        ).notes,
        isEmpty,
      );
      expect(Comparison(columns: const []).notes, isEmpty);
    });
  });

  group('geomeans', () {
    test('per row in two or more suites, over its finite ratios', () {
      final [crypto, z] = geomeanTable().geomeans;
      expect(crypto.row, 'crypto');
      // (0.5 × 0.25 × 1 × 2) ^ (1/4)
      expect(crypto.ratio, closeTo(0.7071067812, 1e-9));
      expect(crypto.cells, 4);
      expect(z.row, 'z');
      expect(z.ratio, closeTo(1, 1e-12));
      expect(z.cells, 2);
    });

    test('none for a single suite, or without a baseline', () {
      expect(significanceTable().geomeans, isEmpty);
      final t = geomeanTable();
      expect(
          Comparison(columns: t.columns, suites: t.suites, baseline: null)
              .geomeans,
          isEmpty);
    });
  });

  group('toJson', () {
    test('writes the headers, metric, baseline, columns and cells', () async {
      final t = await compareTable(
        title: 'Speed',
        columns: ['small', 'large'],
        suites: sampleSuites(),
      );
      final json = t.toJson();
      // The layout's version comes first.
      expect(json.keys.first, 'schema');
      expect(json['schema'], 1);
      expect(json['title'], 'Speed');
      expect(json['metric'], 'Throughput');
      expect(json['suiteHeader'], 'Benchmark');
      expect(json['rowHeader'], 'Variant');
      expect(json['baseline'], 0);
      expect(json['columns'], ['small', 'large']);
      final suites = json['suites']! as List<Object?>;
      final hash = suites.first! as Map<String, Object?>;
      expect(hash['name'], 'Hash');
      final rows = hash['rows']! as List<Object?>;
      final c = rows[2]! as Map<String, Object?>;
      expect(c['name'], 'C');
      final cells = c['cells']! as List<Object?>;
      expect(cells.first, isNull);
      // A measured cell also records when it finished, in UTC.
      final last = {...cells.last! as Map<String, Object?>};
      expect(DateTime.parse(last.remove('measuredAt')! as String).isUtc, true);
      expect(last, fixed(2).toJson());
    });
  });

  group('Comparison.inUnits', () {
    test('a copy whose metric writes other units, the same JSON', () {
      final t = Comparison(
        title: 'T',
        columns: ['x'],
        suiteHeader: 'S',
        rowHeader: 'R',
        baseline: null,
        alpha: null,
        environment: const {'runtime': 'aot'},
        suites: [
          ComparisonSuite('g', [
            ComparisonRow('r', [fixed(2)])
          ]),
        ],
      );
      final bits = t.inUnits(bytes: ByteUnits.bits);
      expect(bits.metric.format(fixed(2)), '4 Gbit/s');
      expect(jsonEncode(bits.toJson()), jsonEncode(t.toJson()));
      expect(bits.suites.single, same(t.suites.single));
      // The suites list is its own: adding to one leaves the other.
      bits.suites.add(const ComparisonSuite('more', []));
      expect(t.suites, hasLength(1));
      expect(t.metric.format(fixed(2)), '500 MB/s');
    });

    test('a time unit for a runtime table', () {
      final t = Comparison(columns: ['x'], metric: Metric.runtime);
      expect(t.inUnits(time: TimeUnit.ns).metric.format(fixed(2)), '2000 ns');
    });
  });

  group('Comparison.fromJson', () {
    test('round trip, with a custom metric and the environment', () async {
      final t = await compareTable(
        title: 'Speed',
        columns: ['small', 'large'],
        suites: sampleSuites(),
        metric: Metric.perSecond('chars'),
        alpha: 0.01,
      );
      final back = Comparison.fromJson(
          jsonDecode(jsonEncode(t.toJson())) as Map<String, Object?>);
      expect(back.toJson(), t.toJson());
      expect(back.metric.name, 'chars/s');
      expect(back.environment['runtime'], t.environment['runtime']);
    });

    test('an unknown metric and no optional fields', () {
      final t = Comparison.fromJson({
        'metric': 'Custom',
        'suiteHeader': 'G',
        'rowHeader': 'R',
        'columns': ['x'],
        'suites': [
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
      final m = t.suites.single.rows.single.cells.single!;
      // An unknown metric scores by rate and formats the runtime.
      expect(t.metric.name, 'Custom');
      expect(t.metric.score(m), m.runsPerSecond);
      expect(t.metric.format(m), '2 µs');
    });

    test('a 0.9 table, with groups and groupHeader', () {
      final t = Comparison.fromJson({
        'metric': 'Rate',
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
      expect(t.suiteHeader, 'G');
      expect(t.suites.single.name, 'g');
      expect(t.toJson(), containsPair('suiteHeader', 'G'));
      expect(t.toJson(), isNot(contains('groups')));
    });

    test('filtered tables keep each suite baseline, pretty or compact',
        () async {
      final filtered = await RunSettings(filter: RegExp('B|C')).apply(
        () => compareTable(
            columns: ['x'],
            baseline: 1,
            suites: {
              'one': (_) => [
                    for (final n in ['A', 'B', 'C'])
                      FixedBenchmark(n, fixed(n == 'B' ? 2 : 1))
                  ],
              'two': (_) => [
                    for (final n in ['B', 'A', 'C']) FixedBenchmark(n, fixed(1))
                  ],
            }),
      );
      final pretty =
          const JsonEncoder.withIndent('  ').convert(filtered.toJson());
      final compact = jsonEncode(filtered.toJson());
      for (final parsed in [
        filtered,
        ...Comparison.parseAll(pretty),
        ...Comparison.parseAll(compact),
        ...Comparison.parseAll('$compact\n$compact')
      ]) {
        expect(parsed.cell(parsed.suites.first, 0, 0).isBaseline, isTrue);
        expect(parsed.cell(parsed.suites.first, 1, 0).ratio, 2);
        for (var row = 0; row < 2; row++) {
          final cell = parsed.cell(parsed.suites.last, row, 0);
          expect(cell.isBaseline, isFalse);
          expect(cell.ratio, isNull);
        }
      }
    });
  });

  group('Comparison.parseAll', () {
    final one = jsonEncode(significanceTable().toJson());

    test('one table per line, skipping blank lines', () {
      expect(Comparison.parseAll('$one\n\n$one\n'), hasLength(2));
    });

    test('a JSON array of tables', () {
      expect(Comparison.parseAll('[$one, $one]'), hasLength(2));
    });

    test('a single table', () {
      expect(Comparison.parseAll(one).single.title, 'T');
    });

    test('blank text: no tables', () {
      expect(Comparison.parseAll('  \n'), isEmpty);
    });

    test('a table with no suites', () {
      final empty = jsonEncode({
        'metric': 'Rate',
        'columns': ['x'],
        'suiteHeader': 'G',
        'rowHeader': 'R',
        'suites': <Object?>[],
      });
      expect(Comparison.parseAll(empty).single.suites, isEmpty);
    });
  });

  group('Comparison.parseAll rejection', () {
    String tableOf(Object? suites) => jsonEncode({
          'metric': 'Rate',
          'columns': ['x'],
          'suiteHeader': 'G',
          'rowHeader': 'R',
          'suites': suites,
        });
    final measurement = fixed(1).toJson();

    // What each input is, the input, and the text of its FormatException.
    final bad = <String, (String, Object)>{
      // The platform's JSON parser writes this one, differently on the web.
      'malformed JSON': ('{', startsWith('FormatException: ')),
      'not a table': (
        '{"metric": "Rate"}',
        'FormatException: Not a comparison table',
      ),
      'not an object': ('[1]', 'FormatException: Expected a JSON object'),
      'a table from a newer microbench': (
        '{"schema": 2, "metric": "Rate"}',
        'FormatException: This table was saved by a newer microbench, with '
            'schema 2; this one reads up to 1. Update microbench to read it.',
      ),
      'not a suite': (
        tableOf([
          {'name': 1}
        ]),
        'FormatException: Not a comparison suite',
      ),
      'rows that are not a list': (
        tableOf([
          {'name': 'g', 'rows': 1}
        ]),
        'FormatException: Not a comparison suite',
      ),
      'not a row': (
        tableOf([
          {
            'name': 'g',
            'rows': [
              {'name': 'r'}
            ]
          }
        ]),
        'FormatException: Not a comparison row',
      ),
      // A cell saved by 0.4.0, which counted runs as `rounds`.
      'a 0.4.0 cell with rounds for runs': (
        tableOf([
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
        'FormatException: Not a measurement',
      ),
    };
    for (final MapEntry(key: what, value: (text, message)) in bad.entries) {
      test('throws FormatException for $what', () {
        expect(() => Comparison.parseAll(text),
            throwsWith<FormatException>(message));
      });
    }
  });
}
