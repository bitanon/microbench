// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'format.dart';

/// The timing result of one benchmark.
///
/// Times are per run of the benchmark. The representative time is the
/// median of the per-batch samples, which resists GC pauses and scheduler
/// noise better than the mean.
class Measurement {
  /// Creates a measurement from already-summarized values.
  const Measurement({
    required this.runtimeMicros,
    required this.bestMicros,
    required this.worstMicros,
    required this.deviationMicros,
    required this.rounds,
    required this.samples,
    this.size = 0,
    this.sampleMicros = const [],
  });

  /// Summarizes per-run times in microseconds, one per measured batch.
  ///
  /// Parameters:
  /// - [perRunMicros]: the samples; must not be empty.
  /// - [rounds]: total runs measured; defaults to the number of samples.
  /// - [size]: units processed per run (see [size]).
  ///
  /// Throws:
  /// - [ArgumentError] if [perRunMicros] is empty.
  factory Measurement.fromSamples(
    List<double> perRunMicros, {
    int? rounds,
    int size = 0,
  }) {
    if (perRunMicros.isEmpty) {
      throw ArgumentError.value(perRunMicros, 'perRunMicros', 'is empty');
    }
    final sorted = List<double>.of(perRunMicros)..sort();
    final median = _median(sorted);
    final deviations = [for (final x in sorted) (x - median).abs()]..sort();
    return Measurement(
      runtimeMicros: median,
      bestMicros: sorted.first,
      worstMicros: sorted.last,
      deviationMicros: _median(deviations),
      rounds: rounds ?? sorted.length,
      samples: sorted.length,
      size: size,
      sampleMicros: List.unmodifiable(sorted),
    );
  }

  /// Restores a measurement written by [toJson].
  factory Measurement.fromJson(Map<String, Object?> json) {
    return Measurement(
      runtimeMicros: (json['runtimeMicros']! as num).toDouble(),
      bestMicros: (json['bestMicros']! as num).toDouble(),
      worstMicros: (json['worstMicros']! as num).toDouble(),
      deviationMicros: (json['deviationMicros']! as num).toDouble(),
      rounds: (json['rounds']! as num).toInt(),
      samples: (json['samples']! as num).toInt(),
      size: (json['size']! as num).toInt(),
      sampleMicros: [
        for (final x in json['sampleMicros'] as List<Object?>? ?? const [])
          (x! as num).toDouble(),
      ],
    );
  }

  /// Median time of one run, in microseconds.
  final double runtimeMicros;

  /// Fastest per-run sample, in microseconds.
  final double bestMicros;

  /// Slowest per-run sample, in microseconds.
  final double worstMicros;

  /// Median absolute deviation of the samples, in microseconds.
  final double deviationMicros;

  /// Total number of runs measured.
  final int rounds;

  /// Number of samples (measured batches).
  final int samples;

  /// Units processed per run, from the benchmark's `size`: usually bytes,
  /// but any unit works with a matching metric.
  final int size;

  /// The per-run time of every sample in microseconds, sorted. Empty when
  /// the measurement was built from summarized values only. Comparisons use
  /// the samples to test whether a difference is significant.
  final List<double> sampleMicros;

  /// Median time of one run, in milliseconds.
  double get runtimeMillis => runtimeMicros / 1000;

  /// Median time of one run, in seconds.
  double get runtimeSeconds => runtimeMicros / 1e6;

  /// Runs per second, from the median time.
  double get rate => 1e6 / runtimeMicros;

  /// Units per second: [size] times [rate].
  double get speed => size * rate;

  /// [deviationMicros] as a fraction of [runtimeMicros]; 0.02 means the
  /// typical sample is within 2% of the median.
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
        'rounds': rounds,
        'samples': samples,
        'size': size,
        'sampleMicros': sampleMicros,
      };

  @override
  String toString() {
    final spread = formatDecimal(relativeDeviation * 100, 1);
    return '${formatDuration(runtimeMicros)}/run ±$spread% '
        '($rounds runs, $samples samples)';
  }
}

double _median(List<double> sorted) {
  final n = sorted.length;
  final m = n >>> 1;
  return n.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
}
