// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Timing parameters for measuring one benchmark.
///
/// A measurement runs in three phases:
///
/// 1. **Warmup**: runs the benchmark repeatedly, in short windows, until the
///    per-call time has stopped improving (the JIT has settled) and at least
///    [warmup] has passed. Measuring before then is what makes two runs of
///    the same benchmark disagree by more than a percent, so [warmup] is a
///    floor, not a fixed length.
/// 2. **Batch sizing**: picks a batch size so one batch takes about
///    [batchTarget]. Timing whole batches keeps every sample far above the
///    timer resolution, which is coarsened to 0.1-1 ms on the web. A run
///    that already outlasts [batchTarget] is measured one per batch, so a
///    slow benchmark still gets several samples within [duration] instead
///    of one long batch.
/// 3. **Exercise**: times batches until the reported low end has stopped
///    moving for [minSamples] samples or more, or until [duration] has
///    passed, whichever comes first. The low end settles within a few dozen
///    batches, so a run usually ends well before [duration]; it is an upper
///    bound, not a target.
///
/// When several benchmarks are measured together (`measureAll`,
/// `measureDiff`, comparisons), each one's [duration] is split into [rounds]
/// that alternate between them in A B B A order, so slow drift such as CPU
/// heating affects all of them alike.
class BenchmarkOptions {
  /// Creates options. All durations should be positive.
  const BenchmarkOptions({
    this.warmup = const Duration(milliseconds: 100),
    this.duration = const Duration(seconds: 2),
    this.batchTarget = const Duration(milliseconds: 25),
    this.minBatch = 10,
    this.minSamples = 40,
    this.rounds = 4,
  });

  /// The default options: 100 ms warmup, up to 2 s exercise in 4 rounds,
  /// 25 ms batches, at least 40 samples.
  static const standard = BenchmarkOptions();

  /// Longer runs for important decisions: 500 ms warmup, up to 5 s exercise
  /// in 8 rounds, 25 ms batches.
  static const thorough = BenchmarkOptions(
    warmup: Duration(milliseconds: 500),
    duration: Duration(seconds: 5),
    rounds: 8,
  );

  /// Short runs for smoke tests and quick iteration: 20 ms warmup, up to
  /// 300 ms exercise, 5 ms batches.
  static const quick = BenchmarkOptions(
    warmup: Duration(milliseconds: 20),
    duration: Duration(milliseconds: 300),
    batchTarget: Duration(milliseconds: 5),
  );

  /// The least time spent warming up before measuring. Warmup may run
  /// longer, until the run has stopped speeding up, which is when the JIT
  /// has settled and the samples stop drifting.
  final Duration warmup;

  /// The longest time spent measuring. Measuring stops sooner once the
  /// reported low end has settled for [minSamples] samples.
  final Duration duration;

  /// Target wall-clock time of one measured batch.
  final Duration batchTarget;

  /// Fewest runs in a measured batch. Used when there is no warmup data to
  /// size a batch from; a run that outlasts [batchTarget] is measured alone
  /// whatever this says.
  final int minBatch;

  /// Fewest batches measured before early stopping can end the exercise
  /// phase. Raise it, to a very large number, to always measure for
  /// [duration] instead of stopping once the low end is stable.
  final int minSamples;

  /// Rounds that benchmarks measured together alternate in; at least 1.
  final int rounds;

  /// A copy of these options with the given fields replaced.
  BenchmarkOptions copyWith({
    Duration? warmup,
    Duration? duration,
    Duration? batchTarget,
    int? minBatch,
    int? minSamples,
    int? rounds,
  }) {
    return BenchmarkOptions(
      warmup: warmup ?? this.warmup,
      duration: duration ?? this.duration,
      batchTarget: batchTarget ?? this.batchTarget,
      minBatch: minBatch ?? this.minBatch,
      minSamples: minSamples ?? this.minSamples,
      rounds: rounds ?? this.rounds,
    );
  }

  /// The batch size for a warmup that did [runs] runs in [micros]
  /// microseconds: enough runs to fill [batchTarget], with [minBatch] as the
  /// fallback when the warmup measured nothing.
  ///
  /// A run that takes longer than [batchTarget] gets a batch of one, so it
  /// still yields a sample on every run and [duration] is spent on samples
  /// rather than on a single oversized batch.
  int batchSize(int runs, int micros) {
    if (runs < 1 || micros <= 0) return minBatch < 1 ? 1 : minBatch;
    final fit = (batchTarget.inMicroseconds * runs / micros).ceil();
    return fit < 1 ? 1 : fit;
  }
}
