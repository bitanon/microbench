// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Helpers shared by the tests. Web-safe: no `dart:io` here (see
// `io_utils.dart` for the VM-only ones).

import 'dart:async';

import 'package:microbench/microbench.dart';
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/run_main.dart'
    show ProgressPlatform, progressZoneKey;
import 'package:test/test.dart';

import 'quiet_web.dart' if (dart.library.io) 'quiet_io.dart';

/// Matches a call that throws a [T] whose `toString()` matches [message].
Matcher throwsWith<T>(Object message) =>
    throwsA(isA<T>().having((e) => '$e', 'toString()', message));

/// A one-group table, [name], of a row per closure in [rows], measured with
/// [options] and written to [out] (by default the settings' sink).
Future<Comparison> closures(
  String name,
  Map<String, FutureOr<Object?> Function()> rows, {
  BenchmarkOptions? options,
  StringSink? out,
}) =>
    runComparison(
      columns: ['Rate'],
      metric: Metric.rate,
      groups: {
        name: (_) => [
              for (final MapEntry(:key, :value) in rows.entries)
                ClosureBenchmark(key, value),
            ],
      },
      options: options,
      out: out,
    );

/// A display that is not a terminal, writing its progress lines to [sink].
ProgressPlatform plainProgress(StringSink sink) => (
      terminal: (
        web: false,
        terminal: false,
        ansi: false,
        columns: 80,
        lines: 24,
        term: null,
        ci: false,
        color: false,
      ),
      sink: sink,
      clock: () => 0,
      child: false,
    );

/// Runs [body] with `runMain`'s progress lines, standard output and
/// anything printed thrown away, so a test that calls `runMain` writes
/// nothing to the terminal. A zone value, print handler or output set
/// inside [body] still wins.
Future<T> quiet<T>(FutureOr<T> Function() body) => withoutStdio(() => runZoned(
      () async => body(),
      zoneValues: {progressZoneKey: plainProgress(StringBuffer())},
      zoneSpecification: ZoneSpecification(print: (_, __, ___, ____) {}),
    ));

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

/// One-run batches, no warmup, one sample in each of two rounds.
const twoRounds = BenchmarkOptions(
  warmup: Duration.zero,
  batchTarget: Duration.zero,
  samples: 2,
  rounds: 2,
  duration: Duration.zero,
);

/// A measurement of [runtimeMicros] per run over [size] bytes, with no
/// spread and no samples.
Measurement fixed(double runtimeMicros, {int size = 1000}) => Measurement(
      runtimeMicros: runtimeMicros,
      bestMicros: runtimeMicros,
      worstMicros: runtimeMicros,
      deviationMicros: 0,
      runs: 1,
      samples: 1,
      size: size,
    );

/// A measurement of [micros] summarized by the 10th percentile, so its
/// time is (close to) its lowest sample.
Measurement sampled(List<double> micros, {int size = 1000}) =>
    Measurement.fromSamples(micros, size: size, statistic: Statistic.p10);

/// A one-column table: group `g` with one row per entry of [rows].
Comparison oneColumn(String? title, Map<String, Measurement?> rows) =>
    Comparison(
      title: title,
      columns: ['x'],
      groups: [
        ComparisonGroup('g', [
          for (final e in rows.entries) ComparisonRow(e.key, [e.value]),
        ]),
      ],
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
/// With 1000 bytes per run, 1us is 8 Gbps. Each call of a group's factory is
/// added to [calls] as `'<group> <column>'`.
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

/// One group `g` with one row `r` of [micros] per run, for [runComparison].
Map<String, List<Benchmark> Function(int)> oneRow(double micros) => {
      'g': (_) => [FixedBenchmark('r', fixed(micros))],
    };

/// A renderer of one's own, to check that `--format` and `--out` can name
/// it: a CSV header and nothing else.
class CsvRenderer extends TableRenderer {
  const CsvRenderer();

  @override
  String header(Comparison table) => 'group,row,column\n';

  @override
  String group(Comparison table, ComparisonGroup group) => '';

  @override
  String footer(Comparison table) => '';
}

/// Busy-waits [micros] microseconds and returns 1: longer than any clock
/// tick, so no batch of such runs times as zero.
int spin(int micros) {
  final watch = Stopwatch()..start();
  while (watch.elapsedMicroseconds < micros) {}
  return 1;
}
