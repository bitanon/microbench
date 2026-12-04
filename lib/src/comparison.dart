// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'benchmark.dart';
import 'environment.dart';
import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'options.dart';
import 'renderer.dart';
import 'settings.dart';
import 'stats.dart';

/// One row of a [ComparisonGroup]: a benchmark's results, one per column.
class ComparisonRow {
  /// Creates a row labeled [name] with one cell per column.
  const ComparisonRow(this.name, this.cells);

  /// Restores a row written by [toJson].
  factory ComparisonRow.fromJson(Map<String, Object?> json) {
    return ComparisonRow(json['name']! as String, [
      for (final cell in json['cells']! as List<Object?>)
        cell == null
            ? null
            : Measurement.fromJson(cell as Map<String, Object?>),
    ]);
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

/// A group of rows compared against each other, such as all libraries that
/// implement one algorithm.
class ComparisonGroup {
  /// Creates a group labeled [name].
  const ComparisonGroup(String name, List<ComparisonRow> rows)
      : this._(name, rows, null);

  const ComparisonGroup._(this.name, this.rows, this._baseline);

  // Null inherits the table baseline. -1 means the filter removed it.
  final int? _baseline;

  /// Restores a group written by [toJson].
  factory ComparisonGroup.fromJson(Map<String, Object?> json) {
    return ComparisonGroup._(
        json['name']! as String,
        [
          for (final row in json['rows']! as List<Object?>)
            ComparisonRow.fromJson(row! as Map<String, Object?>),
        ],
        json['baseline'] as int?);
  }

  /// The group label.
  final String name;

  /// The rows, in the order the benchmarks were given.
  final List<ComparisonRow> rows;

  /// This group as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'name': name,
        if (_baseline != null) 'baseline': _baseline,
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

  /// The p-value of the difference from the baseline (see [mannWhitneyP]);
  /// `null` when there is no [ratio] or too few samples to test.
  final double? pValue;

  /// Whether the difference from the baseline is not significant, so the
  /// [ratio] is likely noise.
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
    this.alpha = 0.05,
    this.environment = const {},
    List<ComparisonGroup>? groups,
  }) : groups = groups ?? <ComparisonGroup>[];

  /// Restores a table written by [toJson]. A metric that is not built in
  /// keeps its name and ranks by rate.
  factory Comparison.fromJson(Map<String, Object?> json) {
    final metricName = json['metric']! as String;
    return Comparison(
      title: json['title'] as String?,
      columns: [
        for (final c in json['columns']! as List<Object?>) c! as String
      ],
      groupHeader: json['groupHeader']! as String,
      rowHeader: json['rowHeader']! as String,
      metric: Metric.byName(metricName) ??
          Metric(name: metricName, score: _rate, format: _runtime),
      baseline: (json['baseline'] as num?)?.toInt(),
      alpha: (json['alpha'] as num?)?.toDouble(),
      environment: {
        for (final e
            in (json['environment'] as Map<String, Object?>? ?? const {})
                .entries)
          e.key: '${e.value}',
      },
      groups: [
        for (final g in json['groups']! as List<Object?>)
          ComparisonGroup.fromJson(g! as Map<String, Object?>),
      ],
    );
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
  /// or `null` to show no ratios.
  final int? baseline;

  /// The significance level: a difference from the baseline with a p-value
  /// at or above it is shown as not significant. `null` disables the test.
  final double? alpha;

  /// Where the table was measured (see [currentEnvironment]).
  final Map<String, String> environment;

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
    final b = group._baseline ?? baseline;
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

  /// Signs that a result may be wrong, one sentence each:
  ///
  /// - a run faster than 1 ns, whose work was probably optimized away;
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
}

/// Parses tables written as JSON: one table per line (as
/// [JsonTableRenderer] and `--save` write them), a JSON array of tables, or
/// a single table.
///
/// Throws:
/// - [FormatException] if the text is not valid JSON.
List<Comparison> parseComparisons(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return [];
  if (trimmed.startsWith('[')) {
    return [
      for (final t in jsonDecode(trimmed) as List<Object?>)
        Comparison.fromJson(t! as Map<String, Object?>),
    ];
  }
  Object? object;
  try {
    object = jsonDecode(trimmed);
  } on FormatException {
    return [
      for (final line in const LineSplitter().convert(trimmed))
        if (line.trim().isNotEmpty)
          Comparison.fromJson(jsonDecode(line) as Map<String, Object?>),
    ];
  }
  return [Comparison.fromJson(object! as Map<String, Object?>)];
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
/// The benchmarks of one column are measured together with [measureAll], in
/// alternating rounds. When [out] is given, the table is written to it with
/// [renderer] as it is measured: the header first, then each group as soon
/// as it finishes.
///
/// Arguments left `null` come from [BenchmarkSettings.current], which also
/// filters rows and receives the finished table.
///
/// Parameters:
/// - [columns]: the column headers.
/// - [groups]: group name to per-column benchmark builder.
/// - [title]: an optional heading.
/// - [groupHeader], [rowHeader]: headers of the two label columns.
/// - [metric]: what the cells rank by.
/// - [baseline]: row index others are compared with; `null` for no ratios.
/// - [alpha]: the significance level for ratios; `null` to show all ratios.
/// - [options]: timing parameters for every benchmark.
/// - [verify]: check that the rows of each group and column return equal
///   results before measuring them.
/// - [out]: where to stream the rendered table.
/// - [renderer]: the output format for [out]; Markdown by default.
/// - [onMeasure]: called after each cell, for progress reporting.
///
/// Throws:
/// - [ArgumentError] if the columns of a group differ in row count.
/// - [OutputMismatchError] if [verify] is set and results differ.
Future<Comparison> runComparison({
  required List<String> columns,
  required Map<String, List<Benchmark> Function(int column)> groups,
  String? title,
  String groupHeader = 'Benchmark',
  String rowHeader = 'Variant',
  Metric metric = Metric.throughput,
  int? baseline = 0,
  double? alpha = 0.05,
  BenchmarkOptions? options,
  bool? verify,
  StringSink? out,
  TableRenderer? renderer,
  void Function(String group, Benchmark benchmark, int column, Measurement?)?
      onMeasure,
}) async {
  final settings = BenchmarkSettings.current;
  final opts = options ?? settings.options ?? BenchmarkOptions.standard;
  final check = verify ?? settings.verify;
  final sink = out ?? settings.out;
  final format = renderer ?? settings.renderer ?? const MarkdownTableRenderer();
  final table = Comparison(
    columns: columns,
    title: title,
    groupHeader: groupHeader,
    rowHeader: rowHeader,
    metric: metric,
    baseline: baseline,
    alpha: alpha,
    environment: currentEnvironment(),
  );
  sink?.write(format.header(table));
  for (final entry in groups.entries) {
    var keep = <int>[];
    var cells = <List<Measurement?>>[];
    var names = <String>[];
    for (var c = 0; c < columns.length; c++) {
      final benchmarks = entry.value(c);
      if (c == 0) {
        names = [for (final b in benchmarks) b.name];
        keep = [
          for (var r = 0; r < benchmarks.length; r++)
            if (settings.includes(title, entry.key, names[r])) r,
        ];
        cells = [
          for (final _ in keep) List<Measurement?>.filled(columns.length, null),
        ];
      } else if (benchmarks.length != names.length) {
        throw ArgumentError(
          'Group "${entry.key}" has ${benchmarks.length} benchmarks in column '
              '$c but ${names.length} in column 0',
          'groups',
        );
      }
      final picked = [for (final r in keep) benchmarks[r]];
      final results = await measureAll(picked, options: opts, verify: check);
      for (var i = 0; i < picked.length; i++) {
        cells[i][c] = results[i];
        onMeasure?.call(entry.key, picked[i], c, results[i]);
      }
    }
    if (keep.isEmpty && names.isNotEmpty) continue;
    final group = ComparisonGroup._(
        entry.key,
        [
          for (var i = 0; i < keep.length; i++)
            ComparisonRow(names[keep[i]], cells[i]),
        ],
        baseline != null && keep.length != names.length
            ? keep.indexOf(baseline)
            : null);
    table.groups.add(group);
    sink?.write(format.group(table, group));
  }
  sink?.write(format.footer(table));
  settings.onComparison?.call(table);
  return table;
}
