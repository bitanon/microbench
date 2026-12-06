// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

/// The zone key of the [RunObserver] that `runMain` installs for progress
/// reporting.
const runObserverKey = #microbench.runObserver;

/// The [RunObserver] of the current zone, if any.
RunObserver? currentRunObserver() =>
    Zone.current[runObserverKey] as RunObserver?;

/// Receives what the measuring is doing, for progress reporting. The engine
/// calls it between timed batches, never inside one.
abstract class RunObserver {
  /// A comparison starts measuring the rows [names] in [column] of [group],
  /// in the table titled [title].
  void cellsStarting(
    String? title,
    String group,
    String column,
    List<String> names,
  );

  /// `measureAll` starts on the benchmarks [names].
  void measuring(List<String> names);

  /// The benchmark at [index] is set up and run once.
  void opening(int index);

  /// A warmup batch of the benchmark at [index] took [perRunMicros] per
  /// run; its best so far is [bestMicros].
  void warming(int index, double perRunMicros, double bestMicros);

  /// The benchmark at [index] finished warming up after [micros].
  void warmed(int index, double micros);

  /// Round [round] (from 0) of [rounds] starts, each recording up to
  /// [perRound] samples per benchmark, in reverse order when [reversed].
  void round(int round, int rounds, int perRound, bool reversed);

  /// The benchmark at [index] recorded a sample of [perRunMicros] per run.
  void sample(int index, double perRunMicros);

  /// The benchmark at [index] recorded its last sample.
  void finished(int index);

  /// The cell of row [row] is measured.
  void cellDone(String row);
}
