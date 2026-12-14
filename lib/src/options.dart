// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'statistic.dart';

/// How long and how often to time each benchmark.
///
/// A measurement runs in three phases (`guides/how-it-works.md` has the
/// details and the reasons):
///
/// 1. **Warmup**: batches of runs, doubled until one batch fills
///    [batchTarget], then repeated until the time per run has stopped
///    improving (the JIT has settled) and at least [warmup] has passed. The
///    best time per run sizes the measured batches to [batchTarget].
/// 2. **Rounds**: [samples] timed batches, split evenly into [rounds].
///    Benchmarks compared together take turns, A B then B A, so slow drift
///    such as CPU heating affects all of them alike.
/// 3. **Summary**: the time per run is the [statistic] of the samples, by
///    default the trimmed mean (see `Statistic.trimmedMean`).
///
/// [duration] caps the measuring time of a slow benchmark, whose batches are
/// a single run: it then records fewer than [samples], but never fewer than
/// one per round.
///
/// {@category Measuring}
final class MeasureOptions {
  /// Creates options.
  const MeasureOptions({
    this.warmup = const Duration(milliseconds: 100),
    this.batchTarget = const Duration(milliseconds: 50),
    this.samples = 40,
    this.rounds = 4,
    this.duration = const Duration(seconds: 2),
    this.statistic = Statistic.trimmedMean,
  });

  /// The default: 40 samples of 50 ms batches in 4 rounds, about 2 seconds
  /// per benchmark after a warmup of at least 100 ms.
  static const standard = MeasureOptions();

  /// For a quick look while writing a benchmark: 12 samples of 5 ms batches
  /// in 2 rounds, after at least 20 ms of warmup.
  static const quick = MeasureOptions(
    warmup: Duration(milliseconds: 20),
    batchTarget: Duration(milliseconds: 5),
    samples: 12,
    rounds: 2,
    duration: Duration(milliseconds: 500),
  );

  /// For close calls and published numbers: 120 samples of 50 ms batches in
  /// 8 rounds, after at least 500 ms of warmup. `microbench` measures it in 3
  /// processes by default (`--processes`), each taking a third of the
  /// samples, rounds and time cap: about 40 samples in 3 rounds each.
  static const full = MeasureOptions(
    warmup: Duration(milliseconds: 500),
    batchTarget: Duration(milliseconds: 50),
    samples: 120,
    rounds: 8,
    duration: Duration(seconds: 10),
  );

  /// The least time spent warming up. Warmup lasts longer while the time
  /// per run keeps improving, up to 2 s more.
  final Duration warmup;

  /// The time one timed batch should take. Longer batches average in more
  /// garbage collection and timer interrupts, so allocating code is charged
  /// for its collections; shorter ones finish sooner.
  final Duration batchTarget;

  /// Timed batches to record per benchmark.
  final int samples;

  /// Rounds the samples are split into, alternating between the benchmarks
  /// of a comparison; at least 1.
  final int rounds;

  /// The most time spent measuring one benchmark, after warmup. Only a
  /// benchmark whose single run takes longer than [batchTarget] reaches it.
  final Duration duration;

  /// How the samples are reduced to the reported time per run.
  final Statistic statistic;

  /// A copy of these options with the given fields replaced.
  MeasureOptions copyWith({
    Duration? warmup,
    Duration? batchTarget,
    int? samples,
    int? rounds,
    Duration? duration,
    Statistic? statistic,
  }) {
    return MeasureOptions(
      warmup: warmup ?? this.warmup,
      batchTarget: batchTarget ?? this.batchTarget,
      samples: samples ?? this.samples,
      rounds: rounds ?? this.rounds,
      duration: duration ?? this.duration,
      statistic: statistic ?? this.statistic,
    );
  }
}
