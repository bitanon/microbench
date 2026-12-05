part of 'table.dart';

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
