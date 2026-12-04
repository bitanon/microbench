// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'benchmark.dart';
import 'measurement.dart';
import 'metric.dart';
import 'options.dart';
import 'renderer.dart';

/// One row of a [ComparisonGroup]: a benchmark's results, one per column.
class ComparisonRow {
  /// Creates a row labeled [name] with one cell per column.
  const ComparisonRow(this.name, this.cells);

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

/// A group of rows compared against each other, such as all libraries that
/// implement one algorithm.
class ComparisonGroup {
  /// Creates a group labeled [name].
  const ComparisonGroup(this.name, this.rows);

  /// The group label.
  final String name;

  /// The rows, in the order the benchmarks were given.
  final List<ComparisonRow> rows;

  /// This group as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'name': name,
        'rows': [for (final row in rows) row.toJson()],
      };
}

/// One cell of a comparison with its ranking worked out, for renderers.
class ComparisonCell {
  /// Creates a cell.
  const ComparisonCell({
    required this.measurement,
    required this.score,
    required this.best,
    required this.isBaseline,
    required this.ratio,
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

  /// Whether this cell was skipped.
  bool get isSkipped => measurement == null;

  /// Whether this cell has the best score in its group and column.
  bool get isBest => measurement != null && score >= best;

  /// [score] as a fraction of [best], from 0 to 1.
  double get fraction => best > 0 ? score / best : 0;
}

/// A measured comparison table: groups of rows, with one column per input.
class Comparison {
  /// Creates a table. [groups] is filled in by [runComparison] as each group
  /// is measured.
  Comparison({
    required this.columns,
    this.title,
    this.groupHeader = 'Benchmark',
    this.rowHeader = 'Variant',
    this.metric = Metric.throughput,
    this.baseline = 0,
    List<ComparisonGroup>? groups,
  }) : groups = groups ?? <ComparisonGroup>[];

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
  /// or `null` to show no ratios.
  final int? baseline;

  /// The measured groups.
  final List<ComparisonGroup> groups;

  /// The cell at [row] and [column] of [group], ranked within its column.
  ComparisonCell cell(ComparisonGroup group, int row, int column) {
    var best = 0.0;
    for (final r in group.rows) {
      final m = r.cells[column];
      if (m != null) {
        final s = metric.score(m);
        if (s > best) best = s;
      }
    }
    final m = group.rows[row].cells[column];
    final score = m == null ? 0.0 : metric.score(m);
    final b = baseline;
    double? ratio;
    if (m != null && b != null && b != row && b < group.rows.length) {
      final base = group.rows[b].cells[column];
      if (base != null) {
        final baseScore = metric.score(base);
        if (baseScore > 0) ratio = score / baseScore;
      }
    }
    return ComparisonCell(
      measurement: m,
      score: score,
      best: best,
      isBaseline: row == b,
      ratio: ratio,
    );
  }

  /// This table as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'title': title,
        'metric': metric.name,
        'groupHeader': groupHeader,
        'rowHeader': rowHeader,
        'baseline': baseline,
        'columns': columns,
        'groups': [for (final group in groups) group.toJson()],
      };
}

/// Measures a comparison table and returns it.
///
/// For each entry of [groups], in order, the builder is called once per
/// column with the column index and returns that column's benchmarks, one per
/// row. Builders run only when their group is measured, so large inputs can
/// be freed between groups. Every column of a group must return the same
/// number of benchmarks; row names come from the first column. Return a
/// [SkippedBenchmark] to leave a cell empty.
///
/// When [out] is given, the table is written to it with [renderer] as it is
/// measured: the header first, then each group as soon as it finishes.
///
/// Parameters:
/// - [columns]: the column headers.
/// - [groups]: group name to per-column benchmark builder.
/// - [title]: an optional heading.
/// - [groupHeader], [rowHeader]: headers of the two label columns.
/// - [metric]: what the cells rank by.
/// - [baseline]: row index others are compared with; `null` for no ratios.
/// - [options]: timing parameters for every benchmark.
/// - [out]: where to stream the rendered table.
/// - [renderer]: the output format for [out].
/// - [onMeasure]: called after each cell, for progress reporting.
///
/// Throws:
/// - [ArgumentError] if the columns of a group differ in row count.
Future<Comparison> runComparison({
  required List<String> columns,
  required Map<String, List<Benchmark> Function(int column)> groups,
  String? title,
  String groupHeader = 'Benchmark',
  String rowHeader = 'Variant',
  Metric metric = Metric.throughput,
  int? baseline = 0,
  BenchmarkOptions options = BenchmarkOptions.standard,
  StringSink? out,
  TableRenderer renderer = const MarkdownTableRenderer(),
  void Function(String group, Benchmark benchmark, int column, Measurement?)?
      onMeasure,
}) async {
  final table = Comparison(
    columns: columns,
    title: title,
    groupHeader: groupHeader,
    rowHeader: rowHeader,
    metric: metric,
    baseline: baseline,
  );
  out?.write(renderer.header(table));
  for (final entry in groups.entries) {
    var names = <String>[];
    var cells = <List<Measurement?>>[];
    for (var c = 0; c < columns.length; c++) {
      final benchmarks = entry.value(c);
      if (c == 0) {
        names = [for (final b in benchmarks) b.name];
        cells = [
          for (var r = 0; r < benchmarks.length; r++)
            List<Measurement?>.filled(columns.length, null),
        ];
      } else if (benchmarks.length != names.length) {
        throw ArgumentError(
          'Group "${entry.key}" has ${benchmarks.length} benchmarks in column '
              '$c but ${names.length} in column 0',
          'groups',
        );
      }
      for (var r = 0; r < benchmarks.length; r++) {
        final benchmark = benchmarks[r];
        Measurement? result;
        if (benchmark is! SkippedBenchmark) {
          result = await benchmark.measure(options);
        }
        cells[r][c] = result;
        onMeasure?.call(entry.key, benchmark, c, result);
      }
    }
    final group = ComparisonGroup(entry.key, [
      for (var r = 0; r < names.length; r++) ComparisonRow(names[r], cells[r]),
    ]);
    table.groups.add(group);
    out?.write(renderer.group(table, group));
  }
  out?.write(renderer.footer(table));
  return table;
}
