// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';

/// Short timing, so measuring tests finish quickly: 6 samples of 1 ms
/// batches in 2 rounds.
const tiny = BenchmarkOptions(
  warmup: Duration(milliseconds: 2),
  batchTarget: Duration(milliseconds: 1),
  samples: 6,
  rounds: 2,
  duration: Duration(milliseconds: 50),
);

/// No warmup and batches of one run: one sample of one run. A benchmark
/// runs 4 times in all: the first run, one warmup batch to calibrate, the
/// discarded settling batch, and the sample.
const single = BenchmarkOptions(
  warmup: Duration.zero,
  batchTarget: Duration.zero,
  samples: 1,
  rounds: 1,
  duration: Duration.zero,
);

/// Runs a benchmark makes with [single] options.
const singleRuns = 4;

/// A measurement of [runtimeMicros] per run over [size] bytes, with no
/// spread.
Measurement fixed(double runtimeMicros, {int size = 1000}) => Measurement(
      runtimeMicros: runtimeMicros,
      bestMicros: runtimeMicros,
      worstMicros: runtimeMicros,
      deviationMicros: 0,
      runs: 1,
      samples: 1,
      size: size,
    );

/// A benchmark that returns a preset measurement without running anything.
class FixedBenchmark extends Benchmark {
  FixedBenchmark(String name, this.result) : super(name, result.size);

  /// The measurement [measure] returns.
  final Measurement result;

  /// Options passed to the last [measure] call.
  BenchmarkOptions? lastOptions;

  @override
  Future<Measurement> measure([
    BenchmarkOptions options = BenchmarkOptions.standard,
  ]) async {
    lastOptions = options;
    return result;
  }
}

/// Hash: A [1us, 4us], B [2us, 1us], C [skipped, 2us]; Solo: X [1us, skipped].
/// With 1000 bytes per run, 1us is 8 Gbps.
Map<String, List<Benchmark> Function(int)> sampleGroups([
  List<String>? calls,
]) {
  return {
    'Hash': (c) {
      calls?.add('Hash $c');
      return [
        FixedBenchmark('A', fixed(c == 0 ? 1 : 4)),
        FixedBenchmark('B', fixed(c == 0 ? 2 : 1)),
        c == 0 ? const SkippedBenchmark('C') : FixedBenchmark('C', fixed(2)),
      ];
    },
    'Solo': (c) {
      calls?.add('Solo $c');
      return [
        c == 0 ? FixedBenchmark('X', fixed(1)) : const SkippedBenchmark('X'),
      ];
    },
  };
}
