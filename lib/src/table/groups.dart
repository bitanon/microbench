part of 'table.dart';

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

  // Null inherits the table baseline. -1 means the filter removed it.
  final int? _baseline;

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
