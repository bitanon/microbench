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

class _Entry {
  const _Entry(this.group, this.benchmark);
  final String group;
  final Benchmark benchmark;
}

final _entries = <_Entry>[];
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
  _entries.add(_Entry(
    _groups.join(' '),
    closureBenchmark(name, run, size: size, setup: setup, teardown: teardown),
  ));
  if (!_scheduled) {
    _scheduled = true;
    Timer.run(() {
      _scheduled = false;
      // Already run by runSuite or runMain, or by an earlier call.
      if (_entries.isEmpty) return;
      runMain(const [], () {});
    });
  }
}

/// Measures every benchmark declared with [benchmark] that has not run yet,
/// as one table with a group per [group], and returns it; `null` when there
/// are none. Declared benchmarks run on their own after `main` returns, so
/// call this only to run them earlier or to get the table.
Future<Comparison?> runRegistered() async {
  if (_entries.isEmpty) return null;
  final entries = List.of(_entries);
  _entries.clear();
  final groups = <String, List<Benchmark>>{};
  var sized = true;
  for (final e in entries) {
    groups
        .putIfAbsent(e.group.isEmpty ? 'Benchmarks' : e.group, () => [])
        .add(e.benchmark);
    if (e.benchmark.size <= 0) sized = false;
  }
  final metric = sized ? Metric.throughput : Metric.rate;
  final settings = BenchmarkSettings.current;
  return runComparison(
    columns: [metric.name],
    groups: {for (final e in groups.entries) e.key: (c) => e.value},
    metric: metric,
    out: settings.out ?? platform.standardOutput(),
    renderer: settings.renderer ?? const TextTableRenderer(),
  );
}
