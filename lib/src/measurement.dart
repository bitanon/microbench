// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'format.dart';
import 'statistic.dart';

/// The timing result of one benchmark.
///
/// Times are per run of the benchmark. The representative time,
/// [runtimeMicros], is a [statistic] of the per-batch samples: by default
/// their mean inside a fence 5 median absolute deviations above the median,
/// which charges the code for the garbage collection it causes while
/// dropping rare, far-off spikes from interference.
/// [bestMicros] is the single best batch.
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
    this.statistic = Statistic.trimmedMean,
  });

  /// Summarizes per-run times in microseconds, one per measured batch.
  ///
  /// Parameters:
  /// - [perRunMicros]: the samples; must not be empty.
  /// - [runs]: total runs measured; defaults to the number of samples.
  /// - [size]: units processed per run (see [size]).
  /// - [statistic]: how the samples are reduced to [runtimeMicros].
  ///
  /// Throws:
  /// - [ArgumentError] if [perRunMicros] is empty.
  factory Measurement.fromSamples(
    List<double> perRunMicros, {
    int? runs,
    int size = 0,
    Statistic statistic = Statistic.trimmedMean,
  }) {
    if (perRunMicros.isEmpty) {
      throw ArgumentError.value(perRunMicros, 'perRunMicros', 'is empty');
    }
    final sorted = List<double>.of(perRunMicros)..sort();
    final median = _median(sorted);
    final deviations = [for (final x in sorted) (x - median).abs()]..sort();
    return Measurement(
      runtimeMicros: statistic.of(sorted),
      bestMicros: sorted.first,
      worstMicros: sorted.last,
      deviationMicros: _median(deviations),
      runs: runs ?? sorted.length,
      samples: sorted.length,
      size: size,
      sampleMicros: List.unmodifiable(sorted),
      statistic: statistic,
    );
  }

  /// Restores a measurement written by [toJson]. A measurement saved before
  /// [statistic] was recorded was summarized by [Statistic.p10].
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
        statistic: switch (json['statistic']) {
          String label => Statistic.byLabel(label) ??
              (throw FormatException('Unknown statistic', label)),
          _ => Statistic.p10,
        },
      );
    }
    throw FormatException('Not a measurement', json);
  }

  /// The representative time of one run, in microseconds: the [statistic]
  /// of the batch samples.
  final double runtimeMicros;

  /// How the samples were reduced to [runtimeMicros]. Measurements compare
  /// fairly only when they share it.
  final Statistic statistic;

  /// Fastest per-run sample, in microseconds.
  final double bestMicros;

  /// Slowest per-run sample, in microseconds.
  final double worstMicros;

  /// Median absolute deviation of the samples from their median, in
  /// microseconds: how far a typical batch strayed.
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

  /// [deviationMicros] as a fraction of [runtimeMicros]: 0.02 means a
  /// typical batch strayed about 2% from the median. It is not a confidence
  /// interval.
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
        'statistic': statistic.label,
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
