// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// 20 samples within 0.4% of [micros]: enough for a significance test.
Measurement around(double micros) => Measurement.fromSamples(
    [for (var i = 0; i < 20; i++) micros + (i % 5) * micros * 0.001]);

/// One table of one cell `g / r / x` on [environment].
Comparison on(Map<String, String> environment) => Comparison(
      columns: ['x'],
      environment: environment,
      suites: [
        ComparisonSuite('g', [
          ComparisonRow('r', [fixed(1)])
        ]),
      ],
    );

void main() {
  group('BenchmarkDiff classification', () {
    late BenchmarkDiff diff;
    setUpAll(() {
      final before = oneColumn('T', {
        'slower': around(10),
        'faster': around(10),
        'small': around(10),
        'noisy': Measurement.fromSamples([5, 10, 15, 20, 25]),
        'gone': fixed(1),
        'skipped': null,
      });
      final after = oneColumn('T', {
        'slower': around(12),
        'faster': around(8),
        'small': around(10.2), // 2%: under the 5% threshold
        'noisy': Measurement.fromSamples([6, 11, 16, 21, 26]),
        'new': fixed(1),
      });
      diff = BenchmarkDiff([before], [after]);
    });

    test('each cell is a regression, improvement, unchanged, added or removed',
        () {
      final kinds = {for (final c in diff.changes) c.label: c.kind};
      expect(kinds, {
        'T / g / slower / x': ChangeKind.regression,
        'T / g / faster / x': ChangeKind.improvement,
        'T / g / small / x': ChangeKind.unchanged,
        'T / g / noisy / x': ChangeKind.unchanged, // not significant
        'T / g / new / x': ChangeKind.added,
        'T / g / gone / x': ChangeKind.removed,
      });
    });

    test('regressions and improvements list their cells', () {
      expect(
          [for (final c in diff.regressions) c.label], ['T / g / slower / x']);
      expect(
          [for (final c in diff.improvements) c.label], ['T / g / faster / x']);
    });

    test('a change carries its ratio and p-value; added cells no ratio', () {
      expect(diff.threshold, 0.05);
      final slower = diff.changes.first;
      expect(slower.ratio, closeTo(1.2, 1e-9));
      expect(slower.pValue, lessThan(0.05));
      expect(diff.changes.last.ratio, isNull);
    });

    test('without samples, any change past the threshold counts', () {
      final within = BenchmarkDiff(
        [
          oneColumn(null, {'r': fixed(10)})
        ],
        [
          oneColumn('', {'r': fixed(11)})
        ],
        threshold: 0.2,
      );
      // An empty title is left out of the label like a missing one.
      expect(within.changes.single.label, 'g / r / x');
      expect(within.changes.single.kind, ChangeKind.unchanged);
      final past = BenchmarkDiff([
        oneColumn(null, {'r': fixed(10)})
      ], [
        oneColumn(null, {'r': fixed(11)})
      ]);
      expect(past.regressions, hasLength(1));
    });
  });

  group('BenchmarkDiff matching', () {
    test('matches whole path components, not their joined text', () {
      Comparison ambiguous(double time) => Comparison(columns: [
            'x'
          ], suites: [
            ComparisonSuite('A / B', [
              ComparisonRow('C', [fixed(time)])
            ]),
            ComparisonSuite('A', [
              ComparisonRow('B / C', [fixed(1)])
            ]),
          ]);
      final diff = BenchmarkDiff([ambiguous(1)], [ambiguous(2)]);
      expect(diff.changes.map((c) => c.kind),
          [ChangeKind.regression, ChangeKind.unchanged]);
    });

    test('rejects a cell that appears twice in one run', () {
      final t = oneColumn('T', {'r': fixed(1)});
      expect(
          () => BenchmarkDiff([t, t], []),
          throwsWith<FormatException>(
              'FormatException: Duplicate benchmark cell: T / g / r / x'));
    });

    /// Table [title] of one cell `g / r / x` of [micros], saved by
    /// [program] when given.
    Comparison saved(String? program, double micros, [String? title]) =>
        Comparison(
          title: title,
          columns: ['x'],
          environment: {if (program != null) 'program': program},
          suites: [
            ComparisonSuite('g', [
              ComparisonRow('r', [fixed(micros)])
            ]),
          ],
        );

    Map<String, ChangeKind> kinds(BenchmarkDiff diff) =>
        {for (final c in diff.changes) c.label: c.kind};

    test('with several programs: matches within each, labeled with it', () {
      // The same cell in two programs, which would otherwise be duplicates.
      final diff = BenchmarkDiff(
        [saved('a.dart', 1), saved('b.dart', 10)],
        [saved('b.dart', 20), saved('a.dart', 1), saved('c.dart', 1)],
      );
      expect(kinds(diff), {
        'b.dart / g / r / x': ChangeKind.regression,
        'a.dart / g / r / x': ChangeKind.unchanged,
        'c.dart / g / r / x': ChangeKind.added,
      });
    });

    test('one program on each side: matches across their names', () {
      final diff =
          BenchmarkDiff([saved('old.dart', 10)], [saved('new.dart', 20)]);
      expect(kinds(diff), {'g / r / x': ChangeKind.regression});
    });

    test('a table without a program: matches by title alone', () {
      final diff = BenchmarkDiff(
        [saved('a.dart', 1, 'A'), saved('b.dart', 1, 'B')],
        [saved(null, 1, 'A')],
      );
      expect(kinds(diff), {
        'A / g / r / x': ChangeKind.unchanged,
        'B / g / r / x': ChangeKind.removed,
      });
    });
  });

  group('BenchmarkDiff statistics', () {
    test('summarizes an old result again with the new statistic', () {
      // Saved by an earlier version: the 10th percentile of samples that
      // spread. The new run has the same samples, so once both use the
      // trimmed mean nothing changed.
      final samples = [for (var i = 10; i < 30; i++) i.toDouble()];
      final old =
          Measurement.fromSamples(samples, size: 7, statistic: Statistic.p10);
      final now = Measurement.fromSamples(samples, size: 7);
      expect(now.runtimeMicros / old.runtimeMicros, greaterThan(1.05));
      final diff = BenchmarkDiff([
        oneColumn(null, {'r': old})
      ], [
        oneColumn(null, {'r': now})
      ]);
      final change = diff.changes.single;
      expect(change.kind, ChangeKind.unchanged);
      expect(change.ratio, 1);
      expect(change.before!.statistic, Statistic.trimmedMean);
      expect(change.before!.size, 7);
      expect(diff.warnings, isEmpty);
    });

    test('warns once when old results have no samples to summarize again', () {
      const old = Measurement(
        runtimeMicros: 10,
        bestMicros: 10,
        worstMicros: 10,
        deviationMicros: 0,
        runs: 1,
        samples: 1,
        statistic: Statistic.p10,
      );
      final diff = BenchmarkDiff([
        oneColumn(null, {'r': old, 's': old})
      ], [
        oneColumn(null, {'r': fixed(10), 's': fixed(10)})
      ]);
      expect(diff.warnings, [
        'some cells were summarized by different statistics '
            '(p10 -> trimmed-mean) and have no samples to redo it, so their '
            'times are not comparable.',
      ]);
    });
  });

  group('BenchmarkDiff environment', () {
    test('warns when the runs used a different runtime', () {
      final diff = BenchmarkDiff(
        [
          on({'runtime': 'aot', 'dart': '3.5', 'os': 'linux'})
        ],
        [
          on({'runtime': 'jit', 'dart': '3.5', 'cpus': '8'})
        ],
      );
      expect(diff.warnings, [
        'the runs differ in runtime (aot -> jit), so their times are not '
            'comparable.',
      ]);
      expect(diff.render(), endsWith('Warning: ${diff.warnings.single}\n'));
    });

    test('no warning for no runs or unknown environments', () {
      expect(BenchmarkDiff([], []).warnings, isEmpty);
      expect(BenchmarkDiff([on({})], [on({})]).warnings, isEmpty);
    });

    test('notes the commits and another microbench version', () {
      final diff = BenchmarkDiff([
        on({'commit': 'abc'})
      ], [
        on({'microbench': '0.10.1', 'commit': 'def+dirty'})
      ]);
      expect(diff.notes, [
        'the runs differ in microbench version (0.9 or older -> 0.10), which '
            'may measure differently.',
        'the runs measured commit abc -> def+dirty.',
      ]);
      expect(diff.warnings, isEmpty);
      expect(
          diff.render(),
          endsWith('1 unchanged\nNote: ${diff.notes[0]}\n'
              'Note: ${diff.notes[1]}\n'));
      expect(diff.renderMarkdown(),
          endsWith('\n\n> **Note:** ${diff.notes[1]}\n'));
      expect(diff.toJson()['notes'], diff.notes);
    });

    test('notes nothing for one commit unknown both times, or a patch', () {
      expect(
          BenchmarkDiff([
            on({'microbench': '0.10.0'})
          ], [
            on({'microbench': '0.10.2'})
          ]).notes,
          isEmpty);
      expect(
          BenchmarkDiff([
            on({})
          ], [
            on({'commit': 'def'})
          ]).notes,
          ['the runs measured commit unknown -> def.']);
      expect(BenchmarkDiff([], [on({})]).notes, isEmpty);
    });
  });

  group('BenchmarkDiff.render', () {
    test('aligns the columns and sums up', () {
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a': fixed(10), 'b': fixed(10), 'gone': fixed(1)})
        ],
        [
          oneColumn(null, {'a': fixed(12), 'b': fixed(9), 'new': fixed(2)})
        ],
      );
      expect(diff.render().split('\n'), [
        'Benchmark     Before  After  Change  Verdict',
        'g / a / x     10 µs   12 µs  +20%    regression',
        'g / b / x     10 µs   9 µs   -10%    improvement',
        'g / new / x   -       2 µs   -       added',
        'g / gone / x  1 µs    -      -       removed',
        '',
        '1 regression, 1 improvement, 1 added, 1 removed; geomean +3.9% over '
            '2 cells',
        '',
      ]);
    });

    test('leaves out the cells kept, and counts them', () {
      final kept = Measurement.fromSamples([5], measuredAt: DateTime.utc(2026));
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a': fixed(10), 'k1': kept, 'k2': kept})
        ],
        [
          oneColumn(null, {'a': fixed(12), 'k1': kept, 'k2': kept})
        ],
      );
      expect(diff.changes, hasLength(3));
      expect(diff.render().split('\n'), [
        'Benchmark  Before  After  Change  Verdict',
        'g / a / x  10 µs   12 µs  +20%    regression',
        '',
        '1 regression, 2 not measured again',
        '',
      ]);
    });
  });

  group('BenchmarkDiff.renderMarkdown', () {
    test('the rows as a Markdown table, then the summary', () {
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a|b': fixed(10), 'gone': fixed(1)})
        ],
        [
          oneColumn(null, {'a|b': fixed(12), 'new': fixed(2)})
        ],
      );
      expect(diff.renderMarkdown().split('\n'), [
        '| Benchmark | Before | After | Change | Verdict |',
        '| --- | ---: | ---: | ---: | --- |',
        r'| g / a\|b / x | 10 µs | 12 µs | +20% | regression |',
        '| g / new / x | - | 2 µs | - | added |',
        '| g / gone / x | 1 µs | - | - | removed |',
        '',
        '1 regression, 1 added, 1 removed',
        '',
      ]);
    });

    test('each warning follows as a quote', () {
      final diff = BenchmarkDiff([
        on({'os': 'linux'})
      ], [
        on({'os': 'windows'})
      ]);
      expect(diff.renderMarkdown(),
          endsWith('1 unchanged\n\n> **Warning:** ${diff.warnings.single}\n'));
    });
  });

  group('BenchmarkDiff.toJson', () {
    test(
        'the threshold, every change with its times, the geomean, the warnings',
        () {
      final kept = Measurement.fromSamples([5], measuredAt: DateTime.utc(2026));
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a': fixed(10), 'k': kept, 'gone': fixed(1)})
        ],
        [
          oneColumn(null, {'a': fixed(12), 'k': kept})
        ],
        threshold: 0.1,
      );
      final json = diff.toJson();
      expect(json.remove('geomean'), closeTo(1.2, 1e-12));
      expect(json, {
        'threshold': 0.1,
        'changes': [
          {
            'label': 'g / a / x',
            'kind': 'regression',
            'beforeMicros': 10.0,
            'afterMicros': 12.0,
            'ratio': 1.2,
            'pValue': null,
            'kept': false,
          },
          {
            'label': 'g / k / x',
            'kind': 'unchanged',
            'beforeMicros': 5.0,
            'afterMicros': 5.0,
            'ratio': 1.0,
            'pValue': null,
            'kept': true,
          },
          {
            'label': 'g / gone / x',
            'kind': 'removed',
            'beforeMicros': 1.0,
            'afterMicros': null,
            'ratio': null,
            'pValue': null,
            'kept': false,
          },
        ],
        'notes': <String>[],
        'warnings': <String>[],
      });
      expect(jsonDecode(jsonEncode(json)), json);
    });
  });

  group('BenchmarkDiff.geomean', () {
    test('the geometric mean of new time over old', () {
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'a': fixed(10), 'b': fixed(10)})
        ],
        [
          oneColumn(null, {'a': fixed(12), 'b': fixed(9)})
        ],
      );
      // √(1.2 × 0.9)
      expect(diff.geomean, closeTo(1.0392304845, 1e-9));
    });

    test('leaves out cells kept, added or removed, and times of 0', () {
      final kept = Measurement.fromSamples([5], measuredAt: DateTime.utc(2026));
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {
            'a': fixed(10),
            'k': kept,
            'gone': fixed(1),
            'from 0': fixed(0),
            'to 0': fixed(5),
            'both 0': fixed(0),
          })
        ],
        [
          oneColumn(null, {
            'a': fixed(12),
            'k': kept,
            'new': fixed(2),
            'from 0': fixed(5),
            'to 0': fixed(0),
            'both 0': fixed(0),
          })
        ],
      );
      expect(diff.geomean, closeTo(1.2, 1e-12));
      // One cell is left, which the summary does not average.
      expect(diff.render(), isNot(contains('geomean')));
    });

    test('null when no cell was measured in both runs', () {
      final diff = BenchmarkDiff(
        [
          oneColumn(null, {'gone': fixed(1)})
        ],
        [
          oneColumn(null, {'new': fixed(2)})
        ],
      );
      expect(diff.geomean, isNull);
      expect(diff.toJson()['geomean'], isNull);
    });
  });

  group('BenchmarkChange.isKept', () {
    final early = DateTime.utc(2026, 1, 1);
    final late = DateTime.utc(2026, 1, 2);
    Measurement at(DateTime? time, [Statistic s = Statistic.trimmedMean]) =>
        Measurement.fromSamples([1, 2, 3], statistic: s, measuredAt: time);
    BenchmarkChange change(Measurement? before, Measurement? after) =>
        BenchmarkDiff([
          oneColumn(null, {if (before != null) 'r': before})
        ], [
          oneColumn(null, {if (after != null) 'r': after})
        ]).changes.single;

    test('the same time: kept, and unchanged', () {
      final c = change(at(early), at(early));
      expect(c.isKept, true);
      expect(c.kind, ChangeKind.unchanged);
      expect(c.ratio, 1);
    });

    test('kept even when the old result is summarized again', () {
      expect(change(at(early, Statistic.median), at(early)).isKept, true);
    });

    test('another time, an unknown one, or one side only: not kept', () {
      expect(change(at(early), at(late)).isKept, false);
      expect(change(at(null), at(null)).isKept, false);
      expect(change(at(early), at(null)).isKept, false);
      expect(change(null, at(early)).isKept, false);
      expect(change(at(early), null).isKept, false);
    });
  });
}
