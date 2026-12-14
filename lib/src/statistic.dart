// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// How the per-run times of a benchmark's samples are reduced to the one
/// time it reports (`Measurement.runtimeMicros`).
///
/// A sample is the per-run time of one batch. Interference (interrupts,
/// other processes) only ever makes a batch slower, but so do costs the code
/// itself causes and users pay for, such as garbage collection. The timer
/// cannot tell the two apart; the statistics differ in how much of the slow
/// end they count. Over many calls a program pays the [mean]; the others
/// trade some of that for steadier numbers. From the steadiest to the most
/// inclusive: [p10], [median], [trimmedMean] (the default), [mean].
///
/// {@category Measuring}
enum Statistic {
  /// The 10th percentile: the cost of the work when nothing interrupts it.
  /// The steadiest from run to run, but it leaves out garbage collection
  /// that hits only some batches, so it can flatter code that allocates.
  p10('p10'),

  /// The middle sample. Ignores interference and any collection that hits
  /// fewer than half of the batches.
  median('median'),

  /// The mean without the slowest 10% of samples. The default: the closest
  /// steady estimate of the [mean], what a program pays over many calls. It
  /// counts the collections the code causes unless they hit fewer than 10%
  /// of the batches, and drops the worst interference.
  trimmedMean('trimmed-mean'),

  /// The mean of all samples: everything the code costs, including
  /// whatever else the machine was doing. The least steady.
  mean('mean');

  const Statistic(this.label);

  /// The name of this statistic on the command line (`--statistic=`) and in
  /// saved results.
  final String label;

  /// The statistic named [label], or `null` if there is none.
  static Statistic? byLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }

  /// This statistic of [sorted], a non-empty list in ascending order.
  double of(List<double> sorted) {
    final n = sorted.length;
    switch (this) {
      case p10:
        final index = (n * 0.1).floor();
        return sorted[index >= n ? n - 1 : index];
      case median:
        return _median(sorted);
      case trimmedMean:
        return _meanOf(sorted, 0, n - (n * 0.1).floor());
      case mean:
        return _meanOf(sorted, 0, n);
    }
  }

  static double _median(List<double> sorted) {
    final n = sorted.length;
    final m = n >>> 1;
    return n.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
  }

  static double _meanOf(List<double> sorted, int start, int end) {
    var sum = 0.0;
    for (var i = start; i < end; i++) {
      sum += sorted[i];
    }
    return sum / (end - start);
  }
}
