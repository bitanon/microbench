part of 'diff.dart';

/// How a benchmark changed between two runs (see [BenchmarkDiff]).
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
class BenchmarkChange {
  /// Creates a change.
  const BenchmarkChange({
    required this.label,
    required this.before,
    required this.after,
    required this.kind,
    this.pValue,
  });

  /// The cell's path: `title / group / row / column`, without an empty title.
  final String label;

  /// The old result; `null` for [ChangeKind.added].
  final Measurement? before;

  /// The new result; `null` for [ChangeKind.removed].
  final Measurement? after;

  /// The verdict.
  final ChangeKind kind;

  /// The p-value of the difference (see [mannWhitneyP]), when both results
  /// have samples.
  final double? pValue;

  /// New median time over old median time: 1.1 is 10% slower. `null` unless
  /// both results exist.
  double? get ratio {
    final b = before;
    final a = after;
    if (b == null || a == null) return null;
    return a.runtimeMicros / b.runtimeMicros;
  }
}
