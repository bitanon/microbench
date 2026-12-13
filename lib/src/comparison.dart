// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'stats.dart';

/// A measured comparison table: groups of rows, with one column per input.
///
/// `runComparison` builds one; declared `benchmark`s build one through it.
final class Comparison {
  /// Creates a table. [groups] is filled in as each group is measured.
  Comparison({
    required this.columns,
    this.title,
    this.groupHeader = 'Benchmark',
    this.rowHeader = 'Variant',
    this.metric = Metric.throughput,
    this.baseline = 0,
    this.alpha = 0.05,
    this.environment = const {},
    List<ComparisonGroup>? groups,
  }) : groups = groups ?? <ComparisonGroup>[];

  /// Restores a table written by [toJson]. A metric that is not built in
  /// keeps its name and ranks by rate.
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a table.
  factory Comparison.fromJson(Map<String, Object?> json) {
    if (json
        case {
          'metric': String metric,
          'columns': List<Object?> columns,
          'groupHeader': String groupHeader,
          'rowHeader': String rowHeader,
          'groups': List<Object?> groups,
        }) {
      return Comparison(
        title: json['title'] as String?,
        columns: [for (final c in columns) '$c'],
        groupHeader: groupHeader,
        rowHeader: rowHeader,
        metric: Metric.byName(metric) ??
            Metric(name: metric, score: _rate, format: _runtime),
        baseline: (json['baseline'] as num?)?.toInt(),
        alpha: (json['alpha'] as num?)?.toDouble(),
        environment: {
          if (json['environment'] case Map<String, Object?> environment)
            for (final MapEntry(:key, :value) in environment.entries)
              key: '$value',
        },
        groups: [for (final g in groups) ComparisonGroup.fromJson(_object(g))],
      );
    }
    throw FormatException('Not a comparison table', json);
  }

  static double _rate(Measurement m) => m.rate;
  static String _runtime(Measurement m) => formatDuration(m.runtimeMicros);

  /// An optional heading shown above the table.
  final String? title;

  /// The column headers, such as input sizes.
  final List<String> columns;

  /// The header of the group-name column.
  final String groupHeader;

  /// The header of the row-name column.
  final String rowHeader;

  /// What the cells rank by.
  final Metric metric;

  /// The index of the row within each group that others are compared with,
  /// or `null` to show no ratios. A group can override it (see
  /// [ComparisonGroup.baseline]).
  final int? baseline;

  /// The significance level: a difference from the baseline with a p-value
  /// at or above it sets [ComparisonCell.isSimilar], which the built-in
  /// renderers do not show. `null` disables the test.
  final double? alpha;

  /// Where and when the table was measured: the runtime (`jit`, `aot`, `js`
  /// or `wasm`); the Dart version, operating system and number of logical
  /// processors when known; and the UTC time.
  final Map<String, String> environment;

  /// The measured groups.
  final List<ComparisonGroup> groups;

  /// Signs that a result may be wrong, one sentence each:
  ///
  /// - a run faster than 1 ns, whose work was probably optimized away;
  /// - a cell whose batches varied by more than 10%, so the machine was
  ///   busy with something else while measuring;
  /// - a row whose time barely changes (under 1.25x) while its size grows
  ///   8x or more, which suggests it does not process its whole input.
  List<String> get warnings {
    final out = <String>[];
    for (final group in groups) {
      for (final row in group.rows) {
        final label = '"${group.name} / ${row.name}"';
        Measurement? small;
        Measurement? large;
        for (var c = 0; c < row.cells.length; c++) {
          final m = row.cells[c];
          if (m == null) continue;
          if (m.runtimeMicros < 0.001) {
            out.add('$label takes ${formatDuration(m.runtimeMicros)} per run '
                'in "${columns[c]}": its work may have been optimized away. '
                'Return the result from run().');
          } else if (m.relativeDeviation > 0.1) {
            out.add('$label varied by '
                '±${formatDecimal(m.relativeDeviation * 100, 0)}% between '
                'batches in "${columns[c]}": the machine was busy. Close other '
                'programs and run again.');
          }
          if (m.size <= 0) continue;
          if (small == null || m.size < small.size) small = m;
          if (large == null || m.size > large.size) large = m;
        }
        if (small != null &&
            large != null &&
            large.size >= 8 * small.size &&
            large.runtimeMicros < 1.25 * small.runtimeMicros) {
          out.add('$label takes about as long for size ${large.size} as for '
              'size ${small.size}: check that run() processes its whole '
              'input.');
        }
      }
    }
    return out;
  }

  /// This table as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'title': title,
        'metric': metric.name,
        'groupHeader': groupHeader,
        'rowHeader': rowHeader,
        'baseline': baseline,
        'alpha': alpha,
        'environment': environment,
        'columns': columns,
        'groups': [for (final group in groups) group.toJson()],
      };

  /// Ranked cells by group, filled on first use and kept: every renderer
  /// walks every cell, so rendering a table twice must not rescore it.
  final _ranked = <ComparisonGroup, List<List<ComparisonCell>>>{};

  /// The cell at [row] and [column] of [group], ranked within its column.
  ComparisonCell cell(ComparisonGroup group, int row, int column) {
    final rows = _ranked[group] ?? _rankGroup(group);
    return rows[row][column];
  }

  List<List<ComparisonCell>> _rankGroup(ComparisonGroup group) {
    final best = List<double>.filled(columns.length, 0);
    for (final r in group.rows) {
      for (var c = 0; c < columns.length; c++) {
        final m = r.cells[c];
        if (m == null) continue;
        final s = metric.score(m);
        if (s > best[c]) best[c] = s;
      }
    }
    return _ranked[group] = [
      for (var r = 0; r < group.rows.length; r++)
        [
          for (var c = 0; c < columns.length; c++) _rank(group, r, c, best[c]),
        ],
    ];
  }

  ComparisonCell _rank(
    ComparisonGroup group,
    int row,
    int column,
    double best,
  ) {
    final m = group.rows[row].cells[column];
    final score = m == null ? 0.0 : metric.score(m);
    final b = group.baseline ?? baseline;
    double? ratio;
    double? p;
    if (m != null && b != null && b != row && b >= 0 && b < group.rows.length) {
      final base = group.rows[b].cells[column];
      if (base != null) {
        final baseScore = metric.score(base);
        if (baseScore > 0) {
          ratio = score / baseScore;
          p = mannWhitneyP(base.sampleMicros, m.sampleMicros);
        }
      }
    }
    final a = alpha;
    return ComparisonCell(
      measurement: m,
      score: score,
      best: best,
      isBaseline: row == b,
      ratio: ratio,
      pValue: p,
      isSimilar: a != null && p != null && p >= a,
    );
  }
}

/// A group of rows compared against each other, such as all libraries that
/// implement one algorithm.
final class ComparisonGroup {
  /// Creates a group labeled [name].
  const ComparisonGroup(this.name, this.rows, {this.baseline});

  /// Restores a group written by [toJson].
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a group.
  factory ComparisonGroup.fromJson(Map<String, Object?> json) {
    if (json case {'name': String name, 'rows': List<Object?> rows}) {
      return ComparisonGroup(
        name,
        [for (final row in rows) ComparisonRow.fromJson(_object(row))],
        baseline: (json['baseline'] as num?)?.toInt(),
      );
    }
    throw FormatException('Not a comparison group', json);
  }

  /// The group label.
  final String name;

  /// The rows, in the order the benchmarks were given.
  final List<ComparisonRow> rows;

  /// The row others are compared with, when it differs from the table's
  /// [Comparison.baseline]: after a filter removed rows, the baseline's new
  /// index, or -1 if the filter removed the baseline itself. `null` uses
  /// the table's.
  final int? baseline;

  /// This group as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'name': name,
        if (baseline != null) 'baseline': baseline,
        'rows': [for (final row in rows) row.toJson()],
      };
}

/// One row of a [ComparisonGroup]: a benchmark's results, one per column.
final class ComparisonRow {
  /// Creates a row labeled [name] with one cell per column.
  const ComparisonRow(this.name, this.cells);

  /// Restores a row written by [toJson].
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a row.
  factory ComparisonRow.fromJson(Map<String, Object?> json) {
    if (json case {'name': String name, 'cells': List<Object?> cells}) {
      return ComparisonRow(name, [
        for (final cell in cells)
          cell == null ? null : Measurement.fromJson(_object(cell)),
      ]);
    }
    throw FormatException('Not a comparison row', json);
  }

  /// The row label, from the benchmark's name.
  final String name;

  /// The result in each column; `null` where the benchmark was skipped.
  final List<Measurement?> cells;

  /// This row as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'name': name,
        'cells': [for (final cell in cells) cell?.toJson()],
      };
}

/// One cell of a comparison with its ranking worked out, for renderers.
final class ComparisonCell {
  /// Creates a cell.
  const ComparisonCell({
    required this.measurement,
    required this.score,
    required this.best,
    required this.isBaseline,
    required this.ratio,
    this.pValue,
    this.isSimilar = false,
  });

  /// The result; `null` when the benchmark was skipped.
  final Measurement? measurement;

  /// The metric score of [measurement]; 0 when skipped.
  final double score;

  /// The best score in this cell's group and column.
  final double best;

  /// Whether this cell is in the group's baseline row.
  final bool isBaseline;

  /// [score] divided by the baseline row's score in this column, above 1 when
  /// faster. `null` for the baseline row itself, for skipped cells, and when
  /// there is no baseline to compare with.
  final double? ratio;

  /// The p-value of the difference from the baseline, by a Mann-Whitney U
  /// test of the samples; `null` when there is no [ratio] or too few samples
  /// to test.
  final double? pValue;

  /// Whether the difference from the baseline is not significant, so the
  /// [ratio] is likely noise. The built-in renderers show the [ratio]
  /// regardless; a custom one can use this.
  final bool isSimilar;

  /// Whether this cell was skipped.
  bool get isSkipped => measurement == null;

  /// Whether this cell has the best score in its group and column.
  bool get isBest => measurement != null && score >= best;

  /// [score] as a fraction of [best], from 0 to 1. A best score can be
  /// infinite when a run is faster than the clock resolution; the best cells
  /// then get 1 and the others 0.
  double get fraction => best > 0 ? (score >= best ? 1 : score / best) : 0;
}

/// Parses tables written as JSON: one table per line (as `--save` and the
/// `json` format write them), a JSON array of tables, or a single table.
///
/// Throws:
/// - [FormatException] if the text is not valid JSON, or not tables.
List<Comparison> parseComparisons(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return [];
  Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    // Several lines, one table each.
    return [
      for (final line in const LineSplitter().convert(trimmed))
        if (line.trim().isNotEmpty)
          Comparison.fromJson(_object(jsonDecode(line))),
    ];
  }
  return switch (decoded) {
    List<Object?> tables => [
        for (final t in tables) Comparison.fromJson(_object(t)),
      ],
    _ => [Comparison.fromJson(_object(decoded))],
  };
}

/// [value] as a JSON object.
///
/// Throws:
/// - [FormatException] if it is not one.
Map<String, Object?> _object(Object? value) => switch (value) {
      Map<String, Object?> map => map,
      _ => throw FormatException('Expected a JSON object', value),
    };
