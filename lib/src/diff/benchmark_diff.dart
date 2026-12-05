part of 'diff.dart';

/// The differences between two runs of the same comparisons, matched by
/// table title, group, row and column. Times are compared, so any metric
/// works.
class BenchmarkDiff {
  /// Compares [before] with [after].
  ///
  /// A cell is a regression when it got slower by more than [threshold] (a
  /// fraction: 0.05 is 5%) and the difference is significant at [alpha], or
  /// cannot be tested for lack of samples. Improvements likewise.
  factory BenchmarkDiff(
    List<Comparison> before,
    List<Comparison> after, {
    double threshold = 0.05,
    double alpha = 0.05,
  }) {
    final old = _cells(before);
    final changes = <BenchmarkChange>[];
    final now = _cells(after);
    for (final e in now.entries) {
      final b = old[e.key];
      final a = e.value;
      if (b == null) {
        changes.add(BenchmarkChange(
            label: e.key.join(' / '),
            before: null,
            after: a,
            kind: ChangeKind.added));
        continue;
      }
      final p = mannWhitneyP(b.sampleMicros, a.sampleMicros);
      final significant = p == null || p < alpha;
      final ratio = a.runtimeMicros / b.runtimeMicros;
      var kind = ChangeKind.unchanged;
      if (significant && ratio > 1 + threshold) {
        kind = ChangeKind.regression;
      } else if (significant && ratio < 1 / (1 + threshold)) {
        kind = ChangeKind.improvement;
      }
      changes.add(BenchmarkChange(
          label: e.key.join(' / '),
          before: b,
          after: a,
          kind: kind,
          pValue: p));
    }
    for (final e in old.entries) {
      if (!now.containsKey(e.key)) {
        changes.add(BenchmarkChange(
            label: e.key.join(' / '),
            before: e.value,
            after: null,
            kind: ChangeKind.removed));
      }
    }
    return BenchmarkDiff._(changes, threshold);
  }

  BenchmarkDiff._(this.changes, this.threshold);

  /// Every matched, added and removed cell, in the order of the new run,
  /// then the removed ones.
  final List<BenchmarkChange> changes;

  /// The smallest change that counts, as a fraction.
  final double threshold;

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

  /// An aligned text table of every change, and a summary line.
  String render() {
    final rows = <List<String>>[
      ['Benchmark', 'Before', 'After', 'Change', 'Verdict'],
      for (final c in changes)
        [
          c.label,
          c.before == null ? '-' : formatDuration(c.before!.runtimeMicros),
          c.after == null ? '-' : formatDuration(c.after!.runtimeMicros),
          _percent(c.ratio),
          c.kind.name,
        ],
    ];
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
    out.writeln();
    final counts = {for (final k in ChangeKind.values) k: 0};
    for (final c in changes) {
      counts[c.kind] = counts[c.kind]! + 1;
    }
    out.writeln([
      for (final k in ChangeKind.values)
        if (counts[k]! > 0) '${counts[k]} ${k.name}',
    ].join(', '));
    return out.toString();
  }
}

String _percent(double? ratio) {
  if (ratio == null) return '-';
  final pct = (ratio - 1) * 100;
  return '${pct >= 0 ? '+' : ''}${formatDecimal(pct, 1)}%';
}

Map<List<String>, Measurement> _cells(List<Comparison> tables) {
  final cells = LinkedHashMap<List<String>, Measurement>(
    equals: deepEquals,
    hashCode: Object.hashAll,
  );
  for (final t in tables) {
    for (final g in t.groups) {
      for (final r in g.rows) {
        for (var c = 0; c < r.cells.length; c++) {
          final m = r.cells[c];
          if (m == null) continue;
          final title = t.title;
          final label = [
            if (title != null && title.isNotEmpty) title,
            g.name,
            r.name,
            t.columns[c],
          ];
          if (cells.containsKey(label)) {
            throw FormatException(
                'Duplicate benchmark cell: ${label.join(" / ")}');
          }
          cells[label] = m;
        }
      }
    }
  }
  return cells;
}
