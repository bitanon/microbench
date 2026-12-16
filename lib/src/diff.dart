// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'comparison.dart';
import 'environment.dart';
import 'format.dart';
import 'measurement.dart';
import 'stats.dart';

/// The differences between two runs of the same comparisons, matched by
/// table title, suite, row and column. Times are compared, so any metric
/// works.
///
/// When either run holds the tables of several programs, and every table
/// of both names its program, as the `microbench` runner saves them, cells
/// match within their program too, and their labels start with it.
///
/// {@category Comparing}
final class BenchmarkDiff {
  /// Compares [before] with [after].
  ///
  /// A cell is a regression when it got slower by more than [threshold] (a
  /// fraction: 0.05 is 5%) and the difference is significant at [alpha], or
  /// cannot be tested for lack of samples. Improvements likewise.
  ///
  /// An old result summarized by another [Measurement.statistic], such as
  /// one saved by an earlier version, is summarized again from its samples
  /// the way the new result is; without samples, [warnings] says so.
  ///
  /// A cell the new run kept from the old one, as `microbench --update` does
  /// for the suites it does not measure again, is in [changes] as
  /// unchanged (see [BenchmarkChange.isKept]); [render] leaves it out.
  factory BenchmarkDiff(
    List<Comparison> before,
    List<Comparison> after, {
    double threshold = 0.05,
    double alpha = 0.05,
  }) {
    final names = [
      for (final run in [before, after])
        {for (final t in run) t.environment['program']},
    ];
    final byProgram =
        names.every((n) => !n.contains(null)) && names.any((n) => n.length > 1);
    final old = _cells(before, byProgram);
    final changes = <BenchmarkChange>[];
    final now = _cells(after, byProgram);
    final mismatched = <String>{};
    for (final MapEntry(key: cell, value: a) in now.entries) {
      var b = old[cell];
      if (b == null) {
        changes.add(BenchmarkChange(
            label: _label(cell),
            before: null,
            after: a,
            kind: ChangeKind.added));
        continue;
      }
      if (b.statistic != a.statistic) {
        if (b.sampleMicros.isEmpty) {
          mismatched.add('${b.statistic.label} -> ${a.statistic.label}');
        } else {
          b = Measurement.fromSamples(b.sampleMicros,
              runs: b.runs,
              size: b.size,
              statistic: a.statistic,
              measuredAt: b.measuredAt);
        }
      }
      final p = mannWhitneyP(b.sampleMicros, a.sampleMicros);
      final significant = p == null || p < alpha;
      final ratio = a.runtimeMicros / b.runtimeMicros;
      changes.add(BenchmarkChange(
          label: _label(cell),
          before: b,
          after: a,
          kind: switch (ratio) {
            _ when significant && ratio > 1 + threshold =>
              ChangeKind.regression,
            _ when significant && ratio < 1 / (1 + threshold) =>
              ChangeKind.improvement,
            _ => ChangeKind.unchanged,
          },
          pValue: p));
    }
    for (final MapEntry(key: cell, value: b) in old.entries) {
      if (!now.containsKey(cell)) {
        changes.add(BenchmarkChange(
            label: _label(cell),
            before: b,
            after: null,
            kind: ChangeKind.removed));
      }
    }
    return BenchmarkDiff._(changes, threshold, _notes(before, after), [
      ..._environmentWarnings(before, after),
      for (final m in mismatched)
        'some cells were summarized by different statistics ($m) and have '
            'no samples to redo it, so their times are not comparable.',
    ]);
  }

  BenchmarkDiff._(this.changes, this.threshold, this.notes, this.warnings);

  /// Every matched, added and removed cell, in the order of the new run,
  /// then the removed ones.
  final List<BenchmarkChange> changes;

  /// The smallest change that counts, as a fraction.
  final double threshold;

  /// What else differs between the two runs, which does not make their
  /// times incomparable: the commits measured, when known, and the
  /// microbench version, when another major or minor one measured them.
  final List<String> notes;

  /// Reasons the two runs may not be comparable: a different runtime, Dart
  /// version or operating system between them, or cells summarized by
  /// different statistics without the samples to redo it.
  final List<String> warnings;

  /// The cells that got significantly slower.
  List<BenchmarkChange> get regressions => [
        for (final c in changes)
          if (c.kind == ChangeKind.regression) c
      ];

  /// The cells that got significantly faster.
  List<BenchmarkChange> get improvements => [
        for (final c in changes)
          if (c.kind == ChangeKind.improvement) c
      ];

  /// The geometric mean of new time over old time (see
  /// [BenchmarkChange.ratio]) over the cells measured in both runs, without
  /// the cells kept (see [BenchmarkChange.isKept]): 0.9 is 10% faster
  /// overall. A ratio that is 0 or not finite, from a time of 0, is left
  /// out. `null` when no cell is left.
  double? get geomean => _geomean?.ratio;

  ({double ratio, int cells})? get _geomean {
    var sum = 0.0;
    var cells = 0;
    for (final c in changes) {
      final ratio = c.ratio;
      if (c.isKept || ratio == null || !ratio.isFinite || ratio <= 0) {
        continue;
      }
      sum += math.log(ratio);
      cells++;
    }
    return cells == 0 ? null : (ratio: math.exp(sum / cells), cells: cells);
  }

  /// The changes [render] lists: all but the cells kept.
  List<BenchmarkChange> get _shown => [
        for (final c in changes)
          if (!c.isKept) c
      ];

  /// The header and one row of text per change in [_shown].
  List<List<String>> get _rows => [
        ['Benchmark', 'Before', 'After', 'Change', 'Verdict'],
        for (final c in _shown)
          [
            c.label,
            _time(c.before),
            _time(c.after),
            _percent(c.ratio),
            c.kind.name,
          ],
      ];

  /// `2 regression, 1 unchanged, 3 not measured again; geomean +4.1% over 3
  /// cells`: how many changes of each kind [render] lists, how many cells
  /// were kept, and the [geomean] when it covers two or more cells.
  String get _summary {
    final shown = _shown;
    final counts = {for (final k in ChangeKind.values) k: 0};
    for (final c in shown) {
      counts.update(c.kind, (n) => n + 1);
    }
    final kept = changes.length - shown.length;
    final summary = [
      for (final k in ChangeKind.values)
        if (counts[k]! > 0) '${counts[k]} ${k.name}',
      if (kept > 0) '$kept not measured again',
    ].join(', ');
    return switch (_geomean) {
      (:final ratio, :final cells) when cells >= 2 =>
        '$summary; geomean ${_percent(ratio)} over $cells cells',
      _ => summary,
    };
  }

  /// An aligned text table of every change but the cells kept (see
  /// [BenchmarkChange.isKept]), and a summary line that counts them and
  /// ends with their [geomean].
  String render() {
    final rows = _rows;
    final widths = List<int>.filled(5, 0);
    for (final row in rows) {
      for (var i = 0; i < row.length; i++) {
        if (row[i].length > widths[i]) widths[i] = row[i].length;
      }
    }
    final out = StringBuffer();
    for (final row in rows) {
      out.writeln([
        for (var i = 0; i < row.length; i++) row[i].padRight(widths[i]),
      ].join('  ').trimRight());
    }
    out
      ..writeln()
      ..writeln(_summary);
    for (final n in notes) {
      out.writeln('Note: $n');
    }
    for (final w in warnings) {
      out.writeln('Warning: $w');
    }
    return out.toString();
  }

  /// The table of [render] in Markdown, for a pull request comment: its
  /// times right-aligned, then the summary line, and each note and warning
  /// as a quote.
  String renderMarkdown() {
    final rows = _rows;
    final out = StringBuffer()
      ..writeln(_markdownRow(rows.first))
      ..writeln('| --- | ---: | ---: | ---: | --- |');
    for (final row in rows.skip(1)) {
      out.writeln(_markdownRow(row));
    }
    out
      ..writeln()
      ..writeln(_summary);
    for (final n in notes) {
      out
        ..writeln()
        ..writeln('> **Note:** $n');
    }
    for (final w in warnings) {
      out
        ..writeln()
        ..writeln('> **Warning:** $w');
    }
    return out.toString();
  }

  /// These changes as JSON-encodable values, for other tools: the
  /// [threshold], every change with its times in microseconds, the
  /// [geomean], the [notes] and the [warnings].
  Map<String, Object?> toJson() => {
        'threshold': threshold,
        'changes': [
          for (final c in changes)
            {
              'label': c.label,
              'kind': c.kind.name,
              'beforeMicros': c.before?.runtimeMicros,
              'afterMicros': c.after?.runtimeMicros,
              'ratio': c.ratio,
              'pValue': c.pValue,
              'kept': c.isKept,
            },
        ],
        'geomean': geomean,
        'notes': notes,
        'warnings': warnings,
      };
}

/// One Markdown table row of [cells], with `|` escaped.
String _markdownRow(List<String> cells) =>
    '| ${cells.map((c) => c.replaceAll('|', r'\|')).join(' | ')} |';

/// The commits the runs measured, when either is known, and the microbench
/// versions that measured them, when their major or minor parts differ.
List<String> _notes(List<Comparison> before, List<Comparison> after) {
  if (before.isEmpty || after.isEmpty) return const [];
  final a = before.first.environment;
  final b = after.first.environment;
  return [
    if (measuredBy(a) != measuredBy(b))
      'the runs differ in microbench version (${measuredBy(a)} -> '
          '${measuredBy(b)}), which may measure differently.',
    if (a['commit'] != null || b['commit'] != null)
      'the runs measured commit ${a['commit'] ?? 'unknown'} -> '
          '${b['commit'] ?? 'unknown'}.',
  ];
}

/// A warning for each environment key whose value differs between the runs.
List<String> _environmentWarnings(
    List<Comparison> before, List<Comparison> after) {
  if (before.isEmpty || after.isEmpty) return const [];
  final a = before.first.environment;
  final b = after.first.environment;
  return [
    for (final key in const ['runtime', 'dart', 'os'])
      if (a[key] != null && b[key] != null && a[key] != b[key])
        'the runs differ in $key (${a[key]} -> ${b[key]}), so their times '
            'are not comparable.',
  ];
}

String _time(Measurement? m) =>
    m == null ? '-' : formatDuration(m.runtimeMicros);

String _percent(double? ratio) {
  if (ratio == null) return '-';
  final pct = (ratio - 1) * 100;
  return '${pct >= 0 ? '+' : ''}${formatDecimal(pct, 1)}%';
}

/// Where a cell sits: records compare by value, so this is a map key.
typedef _Cell = (
  String program,
  String title,
  String suite,
  String row,
  String column
);

/// `program / title / suite / row / column`, without an empty program or
/// title.
String _label(_Cell cell) {
  final (program, title, suite, row, column) = cell;
  return [
    if (program.isNotEmpty) program,
    if (title.isNotEmpty) title,
    suite,
    row,
    column,
  ].join(' / ');
}

/// The cells of [tables], each under its program when [byProgram].
Map<_Cell, Measurement> _cells(List<Comparison> tables, bool byProgram) {
  final cells = <_Cell, Measurement>{};
  for (final t in tables) {
    final program = byProgram ? t.environment['program']! : '';
    for (final g in t.suites) {
      for (final r in g.rows) {
        for (var c = 0; c < r.cells.length; c++) {
          final m = r.cells[c];
          if (m == null) continue;
          final cell = (program, t.title ?? '', g.name, r.name, t.columns[c]);
          if (cells.containsKey(cell)) {
            throw FormatException('Duplicate benchmark cell: ${_label(cell)}');
          }
          cells[cell] = m;
        }
      }
    }
  }
  return cells;
}

/// How a benchmark changed between two runs (see [BenchmarkDiff]).
///
/// {@category Comparing}
enum ChangeKind {
  /// Significantly slower, by more than the threshold.
  regression,

  /// Significantly faster, by more than the threshold.
  improvement,

  /// Within the threshold, or not significantly different.
  unchanged,

  /// Only in the new run.
  added,

  /// Only in the old run.
  removed,
}

/// One cell of a comparison, before and after (see [BenchmarkDiff]).
///
/// {@category Comparing}
final class BenchmarkChange {
  /// Creates a change.
  const BenchmarkChange({
    required this.label,
    required this.before,
    required this.after,
    required this.kind,
    this.pValue,
  });

  /// The cell's path: `title / suite / row / column`, without an empty title.
  final String label;

  /// The old result; `null` for [ChangeKind.added].
  final Measurement? before;

  /// The new result; `null` for [ChangeKind.removed].
  final Measurement? after;

  /// The verdict.
  final ChangeKind kind;

  /// The p-value of the difference, by a Mann-Whitney U test of the
  /// samples, when both results have samples.
  final double? pValue;

  /// Whether the new run kept the old result rather than measuring this
  /// cell again, as `microbench --update` does for the suites it does not
  /// measure: both results have the same [Measurement.measuredAt].
  bool get isKept => switch ((before?.measuredAt, after?.measuredAt)) {
        (final b?, final a?) => a == b,
        _ => false,
      };

  /// New time over old time: 1.1 is 10% slower. `null` unless both results
  /// exist.
  double? get ratio => switch ((before, after)) {
        (final b?, final a?) => a.runtimeMicros / b.runtimeMicros,
        _ => null,
      };
}
