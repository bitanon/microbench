// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'benchmark.dart';
import 'comparison.dart';
import 'main.dart';
import 'metric.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderer.dart';
import 'settings.dart';

/// A declared row: a plain benchmark, or one variant measured in several
/// columns.
class _Declared {
  const _Declared(this.group, this.columns, this.benchmarks);

  final String group;

  /// The column headers of a multi-column benchmark, one per entry in
  /// [benchmarks]; `null` for a plain benchmark.
  final List<String>? columns;

  /// One benchmark for a plain row, one per column for a multi-column row.
  final List<Benchmark> benchmarks;
}

final _entries = <_Declared>[];
final _groups = <String>[];
var _scheduled = false;

/// Declares benchmarks in [body] and runs them with options from [args], the
/// command line given to `main`: `--quick`, `--verify`, `--filter` and the
/// others listed in [runMainUsage].
///
/// ```dart
/// Future<void> main(List<String> args) => runSuite(args, () {
///   group('join', () {
///     benchmark('join', () => words.join());
///     benchmark('StringBuffer', () => (StringBuffer()..writeAll(words)).toString());
///   });
/// });
/// ```
///
/// A plain `void main()` runs declared benchmarks as well, taking options
/// from the `MICROBENCH_ARGS` environment variable, which
/// `dart run microbench <file> -- <options>` sets. Use [runSuite] so
/// that `dart run <file> <options>` works too. This is [runMain] under a
/// name that reads well with [benchmark].
Future<void> runSuite(List<String> args, FutureOr<void> Function() body) =>
    runMain(args, body);

/// Groups the benchmarks declared in [body] under [name]. Nested groups join
/// their names with spaces. The benchmarks of a group are compared with the
/// first one in it.
void group(String name, void Function() body) {
  _groups.add(name);
  try {
    body();
  } finally {
    _groups.removeLast();
  }
}

/// Declares a benchmark of [run], measured once `main` has returned (or at
/// the end of [runSuite]) and printed as a table with the others. After a
/// plain `main`, options come from the `MICROBENCH_ARGS` environment
/// variable (see [runMainUsage]).
///
/// A [run] that returns a [Future] is awaited on every run. Return the
/// result of the work, so it is not optimized away.
///
/// Parameters:
/// - [name]: the row label.
/// - [run]: the code to measure.
/// - [size]: units processed per run; when every benchmark sets it, the
///   table shows throughput instead of runs per second.
/// - [setup], [teardown]: unmeasured code run before and after.
void benchmark(
  String name,
  FutureOr<Object?> Function() run, {
  int size = 0,
  FutureOr<void> Function()? setup,
  FutureOr<void> Function()? teardown,
}) {
  _entries.add(_Declared(
    _groups.join(' '),
    null,
    [closureBenchmark(name, run, size: size, setup: setup, teardown: teardown)],
  ));
  _schedule();
}

/// Declares one row measured in several [columns], such as payload sizes:
///
/// ```dart
/// benchmarkColumns('Base-16 / convertlib', {
///   '1MB': () => toHex(big),
///   '1KB': () => toHex(small),
///   '32B': () => toHex(tiny),
/// });
/// ```
///
/// Every benchmark of a suite must use columns once one does; [benchmark]
/// and [benchmarkColumns] cannot share a run. Columns are shown in the order
/// given by the first row, and every row must give the same ones.
///
/// Parameters:
/// - [name]: the row label.
/// - [columns]: column label to the code to measure in that column; return
///   its result so it is not optimized away.
/// - [sizes]: units processed per run of each column, such as bytes, for
///   throughput; every row must give them too.
///
/// Throws:
/// - [ArgumentError] if [sizes] does not match [columns] in length.
void benchmarkColumns(
  String name,
  Map<String, FutureOr<Object?> Function()> columns, {
  List<int>? sizes,
}) {
  if (sizes != null && sizes.length != columns.length) {
    throw ArgumentError.value(
        sizes, 'sizes', 'must have ${columns.length} entries');
  }
  _entries.add(_Declared(
    _groups.join(' '),
    List<String>.unmodifiable(columns.keys),
    [
      for (var c = 0; c < columns.length; c++)
        closureBenchmark(
          name,
          columns.values.elementAt(c),
          size: sizes == null ? 0 : sizes[c],
        ),
    ],
  ));
  _schedule();
}

void _schedule() {
  if (_scheduled) return;
  _scheduled = true;
  Timer.run(() {
    _scheduled = false;
    // Already run by runSuite or runMain, or by an earlier call.
    if (_entries.isEmpty) return;
    runMain(const [], () {});
  });
}

/// Measures every benchmark declared with [benchmark] that has not run yet,
/// as one table with a group per [group], and returns it; `null` when there
/// are none. Declared benchmarks run on their own after `main` returns, so
/// call this only to run them earlier or to get the table.
///
/// Throws:
/// - [ArgumentError] if the rows mix columns with plain benchmarks, or give
///   different columns.
Future<Comparison?> runRegistered() async {
  if (_entries.isEmpty) return null;
  final entries = List.of(_entries);
  _entries.clear();
  final groups = <String, List<_Declared>>{};
  for (final e in entries) {
    groups
        .putIfAbsent(e.group.isEmpty ? 'Benchmarks' : e.group, () => [])
        .add(e);
  }
  final settings = BenchmarkSettings.current;
  final out = settings.out ?? platform.standardOutput();
  final renderer = settings.renderer ?? const TextTableRenderer();
  final columns = entries.first.columns;
  if (columns == null) {
    var sized = true;
    for (final e in entries) {
      if (e.benchmarks.single.size <= 0) sized = false;
    }
    final metric = sized ? Metric.throughput : Metric.rate;
    return runComparison(
      columns: [metric.name],
      groups: {
        for (final g in groups.entries)
          g.key: (c) => [for (final e in g.value) e.benchmarks.single],
      },
      metric: metric,
      out: out,
      renderer: renderer,
    );
  }
  final sized = [
    for (final e in entries)
      for (final b in e.benchmarks) b.size,
  ].every((size) => size > 0);
  return runComparison(
    columns: columns,
    groups: {
      for (final g in groups.entries)
        g.key: (c) => [for (final e in g.value) e.benchmarks[c]],
    },
    metric: sized ? Metric.throughput : Metric.rate,
    out: out,
    renderer: renderer,
  );
}
