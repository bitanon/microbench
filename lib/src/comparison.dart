// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math' as math;

import 'format.dart';
import 'measurement.dart';
import 'metric.dart';
import 'stats.dart';

/// The version of the JSON that [Comparison.toJson] writes. Tables saved
/// before microbench recorded it are read as version 0.
const _schema = 1;

/// A measured comparison table: suites of rows, with one column per input.
///
/// `compareTable` builds one; declared `benchmark`s build one through it.
///
/// {@category Comparing}
final class Comparison {
  /// Creates a table. [suites] is filled in as each suite is measured.
  Comparison({
    required this.columns,
    this.title,
    this.suiteHeader = 'Benchmark',
    this.rowHeader = 'Variant',
    this.metric = Metric.throughput,
    this.baseline = 0,
    this.alpha = 0.05,
    this.environment = const {},
    List<ComparisonSuite>? suites,
  }) : suites = suites ?? <ComparisonSuite>[];

  /// Restores a table written by [toJson], or by microbench before 0.10.0,
  /// which wrote `groups` and `groupHeader` for [suites] and [suiteHeader].
  /// A metric that is not built in keeps its name and ranks by rate.
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a table, or was written by a
  ///   newer microbench, whose `schema` this one cannot read.
  factory Comparison.fromJson(Map<String, Object?> json) {
    if (json['schema'] case final num schema when schema > _schema) {
      throw FormatException('This table was saved by a newer microbench, '
          'with schema $schema; this one reads up to $_schema. Update '
          'microbench to read it.');
    }
    if ((
      json,
      json['suites'] ?? json['groups'],
      json['suiteHeader'] ?? json['groupHeader'],
    )
        case (
          {
            'metric': String metric,
            'columns': List<Object?> columns,
            'rowHeader': String rowHeader,
          },
          List<Object?> suites,
          String suiteHeader,
        )) {
      return Comparison(
        title: json['title'] as String?,
        columns: [for (final c in columns) '$c'],
        suiteHeader: suiteHeader,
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
        suites: [for (final g in suites) ComparisonSuite.fromJson(_object(g))],
      );
    }
    throw FormatException('Not a comparison table', json);
  }

  static double _rate(Measurement m) => m.runsPerSecond;
  static String _runtime(Measurement m) => formatDuration(m.runtimeMicros);

  /// Parses tables written as JSON: one table per line (as `--save` and the
  /// `json` format write them), a JSON array of tables, or a single table.
  ///
  /// Throws:
  /// - [FormatException] if the text is not valid JSON, or not tables.
  static List<Comparison> parseAll(String text) {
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

  /// An optional heading shown above the table.
  final String? title;

  /// The column headers, such as input sizes.
  final List<String> columns;

  /// The header of the suite-name column.
  final String suiteHeader;

  /// The header of the row-name column.
  final String rowHeader;

  /// What the cells rank by.
  final Metric metric;

  /// The index of the row within each suite that others are compared with
  /// (see [ComparisonCell.ratio]), or `null` for no ratios. A suite can
  /// override it (see [ComparisonSuite.baseline]). Markdown, HTML and CSV
  /// show the ratios; the text and terminal tables compare each cell with
  /// the best of its column instead.
  final int? baseline;

  /// The significance level: a difference from the baseline with a p-value
  /// at or above it sets [ComparisonCell.isSimilar], which the built-in
  /// renderers do not show. `null` disables the test.
  final double? alpha;

  /// Where and when the table was measured: the runtime (`jit`, `aot`, `js`
  /// or `wasm`); the Dart version, operating system and number of logical
  /// processors when known; and the UTC time.
  final Map<String, String> environment;

  /// The measured suites.
  final List<ComparisonSuite> suites;

  /// Facts about where the table was measured that make its numbers differ
  /// from a release build's without making them wrong, one sentence each:
  /// it ran on the JIT, or with asserts on (see [environment]). Unlike
  /// [warnings], a note never fails a run.
  List<String> get notes => [
        if (environment['runtime'] == 'jit')
          'Ran on the JIT, as debug builds do. Release builds are compiled '
              'ahead of time and can rank code differently: measure them '
              'with dart run microbench --target=aot.',
        if (environment['asserts'] == 'on')
          'Ran with asserts on, as in a debug build. Asserts slow code down, '
              'and release builds leave them out.',
      ];

  /// Signs that a result may be wrong, one sentence each:
  ///
  /// - a run faster than 1 ns, whose work was probably optimized away;
  /// - a cell whose batches varied by more than 10%, so the machine was
  ///   busy with something else while measuring;
  /// - a cell timed in batches shorter than 100 steps of the timer (see
  ///   the `timer` of [environment]), whose time may be off by more than 1%;
  /// - a row whose time barely changes (under 1.25x) while its size grows
  ///   8x or more, which suggests it does not process its whole input.
  List<String> get warnings {
    final out = <String>[];
    final timer = switch (environment['timer']) {
      final text? => int.tryParse(text.split(' ').first),
      _ => null,
    };
    for (final suite in suites) {
      for (final row in suite.rows) {
        final label = '"${suite.name} / ${row.name}"';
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
          } else if (timer != null &&
              m.runtimeMicros * m.runs / m.samples * 1000 < 100 * timer) {
            final batch = m.runtimeMicros * m.runs / m.samples;
            out.add('$label was timed in batches of ${formatDuration(batch)} '
                'in "${columns[c]}", but the timer moves in steps of '
                '${formatDuration(timer / 1000)}, so its time may be off by '
                'up to ${formatDecimal(timer / 10 / batch, 0)}%. Measure '
                'longer batches (MeasureOptions.batchTarget).');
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

  /// How each row compares with the baselines over the whole table: for
  /// each row name with a ratio to its suite's baseline (see
  /// [ComparisonCell.ratio]) in two or more suites, the geometric mean of
  /// those ratios, above 1 when faster, and how many cells it covers. In
  /// the order the rows first appear. A ratio that is 0 or not finite, from
  /// a time of 0, is left out.
  ///
  /// The Markdown and HTML renderers show them below the table:
  /// `Geomean vs baseline: crypto 1.75x slower (14 cells)`. The text and
  /// terminal tables compare with the best of each column instead.
  List<({String row, double ratio, int cells})> get geomeans {
    final logs = <String, double>{};
    final cells = <String, int>{};
    final suiteCounts = <String, int>{};
    for (final suite in suites) {
      final seen = <String>{};
      for (var r = 0; r < suite.rows.length; r++) {
        final name = suite.rows[r].name;
        for (var c = 0; c < columns.length; c++) {
          final ratio = cell(suite, r, c).ratio;
          if (ratio == null || !ratio.isFinite || ratio <= 0) continue;
          logs[name] = (logs[name] ?? 0) + math.log(ratio);
          cells[name] = (cells[name] ?? 0) + 1;
          if (seen.add(name)) {
            suiteCounts[name] = (suiteCounts[name] ?? 0) + 1;
          }
        }
      }
    }
    return [
      for (final MapEntry(key: row, value: sum) in logs.entries)
        if (suiteCounts[row]! >= 2)
          (row: row, ratio: math.exp(sum / cells[row]!), cells: cells[row]!),
    ];
  }

  /// This table as JSON-encodable values, starting with the `schema`
  /// version of their layout.
  Map<String, Object?> toJson() => {
        'schema': _schema,
        'title': title,
        'metric': metric.name,
        'suiteHeader': suiteHeader,
        'rowHeader': rowHeader,
        'baseline': baseline,
        'alpha': alpha,
        'environment': environment,
        'columns': columns,
        'suites': [for (final suite in suites) suite.toJson()],
      };

  /// A copy of this table whose metric writes its cells in [bytes] and
  /// [time] (see [Metric.inUnits]), for example to render a saved run in
  /// other units. The two share their suites.
  Comparison inUnits({ByteUnits? bytes, TimeUnit? time}) => Comparison(
        columns: columns,
        title: title,
        suiteHeader: suiteHeader,
        rowHeader: rowHeader,
        metric: metric.inUnits(bytes: bytes, time: time),
        baseline: baseline,
        alpha: alpha,
        environment: environment,
        suites: List.of(suites),
      );

  /// Ranked cells by suite, filled on first use and kept: every renderer
  /// walks every cell, so rendering a table twice must not rescore it.
  final _ranked = <ComparisonSuite, List<List<ComparisonCell>>>{};

  /// The cell at [row] and [column] of [suite], ranked within its column.
  ComparisonCell cell(ComparisonSuite suite, int row, int column) {
    final rows = _ranked[suite] ?? _rankSuite(suite);
    return rows[row][column];
  }

  List<List<ComparisonCell>> _rankSuite(ComparisonSuite suite) {
    final best = List<double>.filled(columns.length, 0);
    for (final r in suite.rows) {
      for (var c = 0; c < columns.length; c++) {
        final m = r.cells[c];
        if (m == null) continue;
        final s = metric.score(m);
        if (s > best[c]) best[c] = s;
      }
    }
    return _ranked[suite] = [
      for (var r = 0; r < suite.rows.length; r++)
        [
          for (var c = 0; c < columns.length; c++) _rank(suite, r, c, best[c]),
        ],
    ];
  }

  ComparisonCell _rank(
    ComparisonSuite suite,
    int row,
    int column,
    double best,
  ) {
    final m = suite.rows[row].cells[column];
    final score = m == null ? 0.0 : metric.score(m);
    final b = suite.baseline ?? baseline;
    double? ratio;
    double? p;
    if (m != null && b != null && b != row && b >= 0 && b < suite.rows.length) {
      final base = suite.rows[b].cells[column];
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

/// A suite of rows compared against each other, such as all libraries that
/// implement one algorithm.
///
/// {@category Comparing}
final class ComparisonSuite {
  /// Creates a suite labeled [name].
  const ComparisonSuite(this.name, this.rows, {this.baseline});

  /// Restores a suite written by [toJson].
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a suite.
  factory ComparisonSuite.fromJson(Map<String, Object?> json) {
    if (json case {'name': String name, 'rows': List<Object?> rows}) {
      return ComparisonSuite(
        name,
        [for (final row in rows) ComparisonRow.fromJson(_object(row))],
        baseline: (json['baseline'] as num?)?.toInt(),
      );
    }
    throw FormatException('Not a comparison suite', json);
  }

  /// The suite label.
  final String name;

  /// The rows, in the order the benchmarks were given.
  final List<ComparisonRow> rows;

  /// The row others are compared with, when it differs from the table's
  /// [Comparison.baseline]: after a filter removed rows, the baseline's new
  /// index, or -1 if the filter removed the baseline itself. `null` uses
  /// the table's.
  final int? baseline;

  /// This suite as JSON-encodable values.
  Map<String, Object?> toJson() => {
        'name': name,
        if (baseline != null) 'baseline': baseline,
        'rows': [for (final row in rows) row.toJson()],
      };
}

/// One row of a [ComparisonSuite]: a benchmark's results, one per column.
///
/// {@category Comparing}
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
///
/// {@category Comparing}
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

  /// The best score in this cell's suite and column.
  final double best;

  /// Whether this cell is in the suite's baseline row.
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
  /// [ratio] is likely noise. The Markdown and HTML renderers show the
  /// [ratio] regardless; a custom one can use this.
  final bool isSimilar;

  /// Whether this cell was skipped.
  bool get isSkipped => measurement == null;

  /// Whether this cell has the best score in its suite and column.
  bool get isBest => measurement != null && score >= best;

  /// [score] as a fraction of [best], from 0 to 1. A best score can be
  /// infinite when a run is faster than the clock resolution; the best cells
  /// then get 1 and the others 0.
  double get fraction => best > 0 ? (score >= best ? 1 : score / best) : 0;
}

/// [value] as a JSON object.
///
/// Throws:
/// - [FormatException] if it is not one.
Map<String, Object?> _object(Object? value) => switch (value) {
      Map<String, Object?> map => map,
      _ => throw FormatException('Expected a JSON object', value),
    };
