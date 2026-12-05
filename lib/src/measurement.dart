// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'format.dart';

/// The timing result of one benchmark.
///
/// Times are per run of the benchmark. The representative time,
/// [runtimeMicros], is the low end of the per-batch samples, not their
/// median: a batch is either interrupted or it is not, so interference and
/// scheduler preemption only ever push a sample up. The floor is the cost of
/// the work itself and repeats from run to run, while the median drifts with
/// whatever else the machine is doing (measured: 0.14% spread on a saturated
/// machine against 0.06% for the floor, and 0.58% against 0.17% under bursty
/// load). [bestMicros] is the single best batch; the representative time is
/// a little above it so one lucky reading cannot stand for the whole run.
final class Measurement {
  /// Creates a measurement from already-summarized values.
  const Measurement({
    required this.runtimeMicros,
    required this.bestMicros,
    required this.worstMicros,
    required this.deviationMicros,
    required this.runs,
    required this.samples,
    this.size = 0,
    this.sampleMicros = const [],
  });

  /// Summarizes per-run times in microseconds, one per measured batch.
  ///
  /// Parameters:
  /// - [perRunMicros]: the samples; must not be empty.
  /// - [runs]: total runs measured; defaults to the number of samples.
  /// - [size]: units processed per run (see [size]).
  ///
  /// Throws:
  /// - [ArgumentError] if [perRunMicros] is empty.
  factory Measurement.fromSamples(
    List<double> perRunMicros, {
    int? runs,
    int size = 0,
  }) {
    if (perRunMicros.isEmpty) {
      throw ArgumentError.value(perRunMicros, 'perRunMicros', 'is empty');
    }
    final sorted = List<double>.of(perRunMicros)..sort();
    final median = _median(sorted);
    final deviations = [for (final x in sorted) (x - median).abs()]..sort();
    return Measurement(
      runtimeMicros: _lowEnd(sorted),
      bestMicros: sorted.first,
      worstMicros: sorted.last,
      deviationMicros: _median(deviations),
      runs: runs ?? sorted.length,
      samples: sorted.length,
      size: size,
      sampleMicros: List.unmodifiable(sorted),
    );
  }

  /// Restores a measurement written by [toJson].
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a measurement.
  factory Measurement.fromJson(Map<String, Object?> json) {
    if (json
        case {
          'runtimeMicros': num runtime,
          'bestMicros': num best,
          'worstMicros': num worst,
          'deviationMicros': num deviation,
          'runs': num runs,
          'samples': num samples,
          'size': num size,
        }) {
      return Measurement(
        runtimeMicros: runtime.toDouble(),
        bestMicros: best.toDouble(),
        worstMicros: worst.toDouble(),
        deviationMicros: deviation.toDouble(),
        runs: runs.toInt(),
        samples: samples.toInt(),
        size: size.toInt(),
        sampleMicros: switch (json['sampleMicros']) {
          List<Object?> xs => [for (final x in xs) (x! as num).toDouble()],
          _ => const [],
        },
      );
    }
    throw FormatException('Not a measurement', json);
  }

  /// The representative time of one run, in microseconds: the 10th
  /// percentile of the batch samples, the cost the work runs at when the
  /// machine does not interrupt it.
  final double runtimeMicros;

  /// Fastest per-run sample, in microseconds.
  final double bestMicros;

  /// Slowest per-run sample, in microseconds.
  final double worstMicros;

  /// Median absolute deviation of the samples from their median, in
  /// microseconds: how much a typical batch ran above the floor.
  final double deviationMicros;

  /// Total number of runs measured, over all samples.
  final int runs;

  /// Number of samples (measured batches).
  final int samples;

  /// Units processed per run, from the benchmark's `size`: usually bytes,
  /// but any unit works with a matching metric.
  final int size;

  /// The per-run time of every sample in microseconds, sorted. Empty when
  /// the measurement was built from summarized values only. Comparisons use
  /// the samples to test whether a difference is significant.
  final List<double> sampleMicros;

  /// [runtimeMicros] in milliseconds.
  double get runtimeMillis => runtimeMicros / 1000;

  /// [runtimeMicros] in seconds.
  double get runtimeSeconds => runtimeMicros / 1e6;

  /// Runs per second, from [runtimeMicros].
  double get rate => 1e6 / runtimeMicros;

  /// Units per second: [size] times [rate].
  double get speed => size * rate;

  /// [deviationMicros] as a fraction of [runtimeMicros]. Because the
  /// representative time is the low end, this is how far a typical batch
  /// ran above the floor: 0.02 means the machine added about 2% to the work
  /// in a typical batch. It is not a confidence interval.
  double get relativeDeviation =>
      runtimeMicros > 0 ? deviationMicros / runtimeMicros : 0;

  /// Mean of [sampleMicros]; [runtimeMicros] when there are no samples.
  double get meanMicros {
    if (sampleMicros.isEmpty) return runtimeMicros;
    var sum = 0.0;
    for (final x in sampleMicros) {
      sum += x;
    }
    return sum / sampleMicros.length;
  }

  /// Sample standard deviation of [sampleMicros]; 0 with fewer than two.
  double get stdDevMicros {
    final n = sampleMicros.length;
    if (n < 2) return 0;
    final mean = meanMicros;
    var sum = 0.0;
    for (final x in sampleMicros) {
      sum += (x - mean) * (x - mean);
    }
    return math.sqrt(sum / (n - 1));
  }

  /// Coefficient of variation: [stdDevMicros] as a fraction of
  /// [meanMicros]. Below 0.1 is reliable; above 0.5 is mostly noise.
  double get cv => meanMicros > 0 ? stdDevMicros / meanMicros : 0;

  /// This measurement as JSON-encodable values.
  Map<String, Object> toJson() => {
        'runtimeMicros': runtimeMicros,
        'bestMicros': bestMicros,
        'worstMicros': worstMicros,
        'deviationMicros': deviationMicros,
        'runs': runs,
        'samples': samples,
        'size': size,
        'sampleMicros': sampleMicros,
      };

  @override
  String toString() {
    final spread = formatDecimal(relativeDeviation * 100, 1);
    return '${formatDuration(runtimeMicros)}/run ±$spread% '
        '($runs runs, $samples samples)';
  }
}

double _median(List<double> sorted) {
  final n = sorted.length;
  final m = n >>> 1;
  return n.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
}

/// The 10th percentile of [sorted]: the cost of the work itself, where the
/// cheapest batches sit. Interference only makes a batch slower, so this
/// does not move with the machine's load the way the median does; taking a
/// low percentile rather than the very first sample keeps one anomalous
/// reading from standing for the whole run.
double _lowEnd(List<double> sorted) {
  final index = (sorted.length * 0.1).floor();
  return sorted[index >= sorted.length ? sorted.length - 1 : index];
}
