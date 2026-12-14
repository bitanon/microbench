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
///
/// {@category Measuring}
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
    this.roundSizes = const [],
    this.processRounds = const [],
    this.measuredAt,
  });

  /// Summarizes per-run times in microseconds, one per measured batch.
  ///
  /// Parameters:
  /// - [perRunMicros]: the samples; must not be empty.
  /// - [runs]: total runs measured; defaults to the number of samples.
  /// - [size]: units processed per run (see [size]).
  /// - [statistic]: how the samples are reduced to [runtimeMicros].
  /// - [roundSizes]: how many consecutive samples each round recorded (see
  ///   [roundSizes]); empty when unknown.
  /// - [processRounds]: how many consecutive rounds each process recorded
  ///   (see [processRounds]); empty for one process.
  /// - [measuredAt]: when it was measured (see [measuredAt]).
  ///
  /// [marginMicros] comes from resampling the processes and their rounds
  /// (see [marginMicros]).
  ///
  /// Throws:
  /// - [ArgumentError] if [perRunMicros] is empty, [roundSizes] does not
  ///   add up to its length, or [processRounds] does not add up to the
  ///   number of rounds.
  factory Measurement.fromSamples(
    List<double> perRunMicros, {
    int? runs,
    int size = 0,
    Statistic statistic = Statistic.trimmedMean,
    List<int> roundSizes = const [],
    List<int> processRounds = const [],
    DateTime? measuredAt,
  }) {
    if (perRunMicros.isEmpty) {
      throw ArgumentError.value(perRunMicros, 'perRunMicros', 'is empty');
    }
    if (roundSizes.isNotEmpty &&
        roundSizes.fold<int>(0, (a, b) => a + b) != perRunMicros.length) {
      throw ArgumentError.value(
          roundSizes, 'roundSizes', 'does not add up to the samples');
    }
    if (processRounds.isNotEmpty &&
        processRounds.fold<int>(0, (a, b) => a + b) != roundSizes.length) {
      throw ArgumentError.value(
          processRounds, 'processRounds', 'does not add up to the rounds');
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
      sampleMicros: List.unmodifiable(perRunMicros),
      statistic: statistic,
      marginMicros: _margin(perRunMicros, roundSizes, processRounds, statistic),
      roundSizes: List.unmodifiable(roundSizes),
      processRounds: List.unmodifiable(processRounds),
      measuredAt: measuredAt,
    );
  }

  /// Pools [measurements] of the same benchmark, such as one per process,
  /// into one: their samples together, summarized by the first one's
  /// statistic, measured at the latest of their [measuredAt]s.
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
    final rounds = <int>[];
    final processes = <int>[];
    DateTime? latest;
    for (final m in measurements) {
      if (m.sampleMicros.isEmpty) {
        throw ArgumentError.value(m, 'measurements', 'has no samples');
      }
      if (m.measuredAt case final at?
          when latest == null || at.isAfter(latest)) {
        latest = at;
      }
      runs += m.runs;
      samples.addAll(m.sampleMicros);
      // Without its rounds known, a measurement is one round of its own;
      // without its processes known, one process.
      final own = m.roundSizes.isEmpty ? [m.sampleMicros.length] : m.roundSizes;
      rounds.addAll(own);
      processes
          .addAll(m.processRounds.isEmpty ? [own.length] : m.processRounds);
    }
    final first = measurements.first;
    return Measurement.fromSamples(samples,
        runs: runs,
        size: first.size,
        statistic: first.statistic,
        roundSizes: rounds,
        processRounds: processes,
        measuredAt: latest);
  }

  /// Restores a measurement written by [toJson]. A measurement saved before
  /// [statistic] was recorded was summarized by [Statistic.p10]. One saved
  /// with a statistic that microbench 0.10.0 removed (`iq-mean`,
  /// `hodges-lehmann`, `fenced-mean`) is summarized again from its samples
  /// by [Statistic.trimmedMean].
  ///
  /// Throws:
  /// - [FormatException] if [json] is not a measurement, or names an unknown
  ///   statistic, or a removed one without samples to summarize again.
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
      final sampleMicros = switch (json['sampleMicros']) {
        List<Object?> xs => [for (final x in xs) (x! as num).toDouble()],
        _ => const <double>[],
      };
      final roundSizes = _ints(json['roundSizes']);
      final processRounds = _ints(json['processRounds']);
      final measuredAt = switch (json['measuredAt']) {
        String time => DateTime.parse(time),
        _ => null,
      };
      final label = json['statistic'];
      final statistic =
          label is String ? Statistic.byLabel(label) : Statistic.p10;
      if (statistic == null) {
        if (!_removedStatistics.contains(label)) {
          throw FormatException('Unknown statistic', label);
        }
        if (sampleMicros.isEmpty) {
          throw FormatException(
              'Statistic removed in microbench 0.10.0, and no samples to '
              'summarize again',
              label);
        }
        return Measurement.fromSamples(sampleMicros,
            runs: runs.toInt(),
            size: size.toInt(),
            statistic: Statistic.trimmedMean,
            roundSizes: roundSizes,
            processRounds: processRounds,
            measuredAt: measuredAt);
      }
      return Measurement(
        runtimeMicros: runtime.toDouble(),
        bestMicros: best.toDouble(),
        worstMicros: worst.toDouble(),
        deviationMicros: deviation.toDouble(),
        runs: runs.toInt(),
        samples: samples.toInt(),
        size: size.toInt(),
        sampleMicros: sampleMicros,
        statistic: statistic,
        marginMicros: (json['marginMicros'] as num?)?.toDouble() ?? 0,
        roundSizes: roundSizes,
        processRounds: processRounds,
        measuredAt: measuredAt,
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
  /// microseconds; 0 when unknown.
  ///
  /// Only a measurement pooled from two or more processes has one (see
  /// [processRounds]): most of the difference between runs of a benchmark
  /// comes from the process itself (memory layout, compilation, the core it
  /// ran on), which no amount of samples from one process can show. It
  /// comes from a two-level bootstrap: 1000 times, the processes are drawn
  /// again with replacement, and within each drawn process its rounds; the
  /// middle 95% of the [statistic]s of those draws is the interval. The
  /// draws use a fixed seed, so the same samples give the same margin on
  /// every platform.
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

  /// The per-run time of every sample in microseconds, in the order they
  /// were measured: round by round, and process by process when pooled.
  /// Empty when the measurement was built from summarized values only.
  /// Comparisons use the samples to test whether a difference is
  /// significant.
  final List<double> sampleMicros;

  /// How many consecutive [sampleMicros] each round recorded, in order;
  /// pooled measurements list the rounds of every process. Empty when
  /// unknown, such as for results saved by earlier versions.
  final List<int> roundSizes;

  /// How many consecutive [roundSizes] each process recorded, in order,
  /// when this measurement pools several processes; empty for one.
  final List<int> processRounds;

  /// When this was measured, in UTC: `compareTable` records it as each
  /// column of a suite finishes, and a pooled measurement takes the latest
  /// of its parts. `null` when unknown, such as for a measurement made
  /// some other way or saved by an earlier version.
  ///
  /// A cell that `microbench --update` kept from the saved run keeps its time,
  /// so `microbench diff` can tell it from the cells measured again (see
  /// `BenchmarkChange.isKept`).
  final DateTime? measuredAt;

  /// The number of processes this measurement pools: at least 1.
  int get processes => processRounds.isEmpty ? 1 : processRounds.length;

  /// [runtimeMicros] in milliseconds.
  double get runtimeMillis => runtimeMicros / 1000;

  /// [runtimeMicros] in seconds.
  double get runtimeSeconds => runtimeMicros / 1e6;

  /// Runs per second, from [runtimeMicros].
  double get runsPerSecond => 1e6 / runtimeMicros;

  /// Units per second: [size] times [runsPerSecond].
  double get throughput => size * runsPerSecond;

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
        'roundSizes': roundSizes,
        'processRounds': processRounds,
        if (measuredAt case final at?) 'measuredAt': at.toIso8601String(),
      };

  @override
  String toString() {
    final margin =
        marginMicros > 0 ? ' ±${formatDecimal(relativeMargin * 100, 1)}%' : '';
    final outliers = this.outliers;
    return '${formatDuration(runtimeMicros)}/run$margin '
        '($runs runs, $samples samples'
        '${switch (outliers) {
      0 => '',
      1 => ', 1 outlier',
      _ => ', $outliers outliers',
    }})';
  }

  /// How many [sampleMicros] lie outside Tukey's fences: more than 1.5
  /// interquartile ranges below the first quartile or above the third. For
  /// information only: a few are usual, from garbage collection or other
  /// programs, and the default statistic, the trimmed mean, leaves out the
  /// slowest samples. 0 with fewer than 4 samples.
  int get outliers {
    if (sampleMicros.length < 4) return 0;
    final sorted = List.of(sampleMicros)..sort();
    final q1 = _quantile(sorted, 0.25);
    final q3 = _quantile(sorted, 0.75);
    final fence = 1.5 * (q3 - q1);
    return sorted.where((s) => s < q1 - fence || s > q3 + fence).length;
  }
}

/// The [q] quantile of [sorted], at least 4 values in ascending order, for
/// [q] up to 0.75: interpolated between the two nearest values.
double _quantile(List<double> sorted, double q) {
  final at = q * (sorted.length - 1);
  final i = at.floor();
  return sorted[i] + (sorted[i + 1] - sorted[i]) * (at - i);
}

/// [m] with [Measurement.measuredAt] set to [at].
Measurement measuredAtTime(Measurement m, DateTime at) => Measurement(
      runtimeMicros: m.runtimeMicros,
      bestMicros: m.bestMicros,
      worstMicros: m.worstMicros,
      deviationMicros: m.deviationMicros,
      runs: m.runs,
      samples: m.samples,
      size: m.size,
      sampleMicros: m.sampleMicros,
      statistic: m.statistic,
      marginMicros: m.marginMicros,
      roundSizes: m.roundSizes,
      processRounds: m.processRounds,
      measuredAt: at,
    );

/// [m] summarized by [statistic] from its samples, keeping its rounds,
/// processes and time; [m] itself when it already is, or has no samples.
Measurement summarizedBy(Measurement m, Statistic statistic) =>
    m.statistic == statistic || m.sampleMicros.isEmpty
        ? m
        : Measurement.fromSamples(m.sampleMicros,
            runs: m.runs,
            size: m.size,
            statistic: statistic,
            roundSizes: m.roundSizes,
            processRounds: m.processRounds,
            measuredAt: m.measuredAt);

/// The labels of the statistics microbench 0.10.0 removed.
const _removedStatistics = {'iq-mean', 'hodges-lehmann', 'fenced-mean'};

List<int> _ints(Object? json) => switch (json) {
      List<Object?> xs => [for (final x in xs) (x! as num).toInt()],
      _ => const [],
    };

/// Resamples drawn to find [Measurement.marginMicros].
const _resamples = 1000;

/// Half the width of the middle 95% of [statistic] over [_resamples]
/// two-level bootstrap draws of [samples]: processes (of [processRounds]
/// rounds each), then the rounds (of [roundSizes] samples each) of every
/// drawn process. 0 with fewer than two processes.
double _margin(
  List<double> samples,
  List<int> roundSizes,
  List<int> processRounds,
  Statistic statistic,
) {
  final k = processRounds.length;
  if (k < 2) return 0;
  final roundStart = List<int>.filled(roundSizes.length + 1, 0);
  for (var r = 0; r < roundSizes.length; r++) {
    roundStart[r + 1] = roundStart[r] + roundSizes[r];
  }
  final processStart = List<int>.filled(k, 0);
  for (var p = 1; p < k; p++) {
    processStart[p] = processStart[p - 1] + processRounds[p - 1];
  }
  // xorshift32 with a fixed seed: the same sequence on the VM and the web.
  var x = 0x9E3779B9;
  int next(int bound) {
    x = (x ^ (x << 13)) & 0xFFFFFFFF;
    x ^= x >>> 17;
    x = (x ^ (x << 5)) & 0xFFFFFFFF;
    return x % bound;
  }

  final values = List<double>.filled(_resamples, 0);
  final resample = <double>[];
  for (var b = 0; b < _resamples; b++) {
    resample.clear();
    for (var p = 0; p < k; p++) {
      final process = next(k);
      final rounds = processRounds[process];
      for (var r = 0; r < rounds; r++) {
        final round = processStart[process] + next(rounds);
        for (var i = roundStart[round]; i < roundStart[round + 1]; i++) {
          resample.add(samples[i]);
        }
      }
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
