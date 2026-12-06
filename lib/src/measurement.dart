// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'format.dart';
import 'statistic.dart';

/// The timing result of one benchmark.
///
/// Times are per run of the benchmark. The representative time,
/// [runtimeMicros], is a [statistic] of the per-batch samples: by default
/// their mean without the slowest 10%, which charges the code for the
/// garbage collection it causes while dropping the worst interference.
/// [marginMicros] says how precise it is, and [bestMicros] is the single
/// best batch.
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
    this.marginMicros = 0,
  });

  /// Summarizes per-run times in microseconds, one per measured batch.
  ///
  /// Parameters:
  /// - [perRunMicros]: the samples; must not be empty.
  /// - [runs]: total runs measured; defaults to the number of samples.
  /// - [size]: units processed per run (see [size]).
  /// - [statistic]: how the samples are reduced to [runtimeMicros].
  ///
  /// [marginMicros] comes from resampling the samples (see [marginMicros]).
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
      marginMicros: _margin(sorted, statistic),
    );
  }

  /// Pools [measurements] of the same benchmark, such as one per process,
  /// into one: their samples together, summarized by the first one's
  /// statistic.
  ///
  /// Throws:
  /// - [ArgumentError] if [measurements] is empty, or one of them has no
  ///   samples.
  factory Measurement.pooled(List<Measurement> measurements) {
    if (measurements.isEmpty) {
      throw ArgumentError.value(measurements, 'measurements', 'is empty');
    }
    var runs = 0;
    final samples = <double>[];
    for (final m in measurements) {
      if (m.sampleMicros.isEmpty) {
        throw ArgumentError.value(m, 'measurements', 'has no samples');
      }
      runs += m.runs;
      samples.addAll(m.sampleMicros);
    }
    final first = measurements.first;
    return Measurement.fromSamples(samples,
        runs: runs, size: first.size, statistic: first.statistic);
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
        marginMicros: (json['marginMicros'] as num?)?.toDouble() ?? 0,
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

  /// Half the width of a 95% confidence interval of [runtimeMicros], in
  /// microseconds: the true time per run lies within this much of it, as
  /// far as the batch-to-batch noise of this measurement can tell. 0 when
  /// unknown, such as for a measurement saved before it was recorded.
  ///
  /// It comes from a bootstrap: the samples are resampled with replacement
  /// 1000 times, with a fixed seed so the result is the same on every
  /// platform, and the middle 95% of the resampled [statistic]s is the
  /// interval. Slow drift between processes is not in it; pool several
  /// processes (`--processes`) to include that.
  final double marginMicros;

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
  /// typical batch strayed about 2% from the median. For the precision of
  /// [runtimeMicros] itself, see [relativeMargin].
  double get relativeDeviation =>
      runtimeMicros > 0 ? deviationMicros / runtimeMicros : 0;

  /// [marginMicros] as a fraction of [runtimeMicros]: 0.004 means the true
  /// time is within about 0.4% of it, with 95% confidence.
  double get relativeMargin =>
      runtimeMicros > 0 ? marginMicros / runtimeMicros : 0;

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
        'marginMicros': marginMicros,
      };

  @override
  String toString() {
    final margin = formatDecimal(relativeMargin * 100, 1);
    return '${formatDuration(runtimeMicros)}/run ±$margin% '
        '($runs runs, $samples samples)';
  }
}

/// Resamples drawn to find [Measurement.marginMicros].
const _resamples = 1000;

/// Half the width of the middle 95% of [statistic] over [_resamples]
/// bootstrap resamples of [sorted].
double _margin(List<double> sorted, Statistic statistic) {
  final n = sorted.length;
  if (n < 2) return 0;
  // xorshift32 with a fixed seed: the same sequence on the VM and the web.
  var x = 0x9E3779B9;
  final values = List<double>.filled(_resamples, 0);
  final resample = List<double>.filled(n, 0);
  for (var b = 0; b < _resamples; b++) {
    for (var i = 0; i < n; i++) {
      x = (x ^ (x << 13)) & 0xFFFFFFFF;
      x ^= x >>> 17;
      x = (x ^ (x << 5)) & 0xFFFFFFFF;
      resample[i] = sorted[x % n];
    }
    resample.sort();
    values[b] = statistic.of(resample);
  }
  values.sort();
  final low = values[(_resamples * 0.025).floor()];
  final high = values[(_resamples * 0.975).floor() - 1];
  return (high - low) / 2;
}

double _median(List<double> sorted) {
  final n = sorted.length;
  final m = n >>> 1;
  return n.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
}
