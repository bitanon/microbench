part of 'table.dart';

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

  /// Ranked cells by group, filled on first use and kept: every renderer
  /// walks every cell, so rendering a table twice must not rescore it.
  final _ranked = <ComparisonGroup, List<List<ComparisonCell>>>{};

  /// The cell at [row] and [column] of [group], ranked within its column.
  ComparisonCell cell(ComparisonGroup group, int row, int column) {
    final rows = _ranked[group] ?? _rankGroup(group);
    return rows[row][column];
  }

  /// Ranks every cell of [group] once and keeps the result.
  List<List<ComparisonCell>> _rankGroup(ComparisonGroup group) {
    final rows = [
      for (final _ in group.rows)
        List<ComparisonCell>.filled(columns.length, _placeholder,
            growable: false),
    ];
    // Best per column, from one pass over the rows.
    final best = List<double>.filled(columns.length, 0);
    for (final r in group.rows) {
      for (var c = 0; c < columns.length; c++) {
        final m = r.cells[c];
        if (m == null) continue;
        final s = metric.score(m);
        if (s > best[c]) best[c] = s;
      }
    }
    for (var r = 0; r < group.rows.length; r++) {
      for (var c = 0; c < columns.length; c++) {
        rows[r][c] = _rank(group, r, c, best[c]);
      }
    }
    return _ranked[group] = rows;
  }

  /// Ranks one cell, given the best score of its column.
  ComparisonCell _rank(
    ComparisonGroup group,
    int row,
    int column,
    double best,
  ) {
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
}

/// A cell that never shows, used to fill a group's ranking before ranking.
const _placeholder = ComparisonCell(
  measurement: null,
  score: 0,
  best: 0,
  isBaseline: false,
  ratio: null,
);
