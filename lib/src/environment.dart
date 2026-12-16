// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:math' as math;

import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'version.dart';

/// The environment variable in which the `microbench` runner passes the
/// commit it measures: its hash, with `+dirty` when tracked files changed.
const commitVariable = 'MICROBENCH_COMMIT';

/// [commitVariable] for programs compiled for the web, which read no
/// environment variables: set by `--target=js,wasm`.
const _definedCommit = String.fromEnvironment('microbench.commit');

/// The environment variable in which the `microbench` runner names the
/// program it runs: its path from the project folder, with `/` between
/// folders, such as `benchmark/string_benchmark.dart`.
const programVariable = 'MICROBENCH_PROGRAM';

/// [programVariable] for programs compiled for the web: set by
/// `--target=js,wasm`.
const _definedProgram = String.fromEnvironment('microbench.program');

/// The zone key of a program name that replaces [programVariable], for
/// tests.
const programZoneKey = #microbench.program;

/// The program the `microbench` runner runs, as [programVariable] names it;
/// `null` for a program started some other way.
String? runnerProgram() {
  final name = Zone.current[programZoneKey] as String? ??
      platform.environmentVariable(programVariable) ??
      _definedProgram;
  return name.isEmpty ? null : name;
}

/// How this code runs: `jit` (`dart run`), `aot` (a compiled executable),
/// `js` (dart2js) or `wasm` (dart2wasm).
///
/// Numbers from different runtimes are not comparable: AOT has no warmup,
/// and the web compilers have different costs.
String detectRuntime() => platform.runtimeName();

/// Where the benchmarks run, recorded with every comparison:
///
/// - `runtime` (see [detectRuntime]);
/// - `dart`, `os` and `cpus`, the Dart version, operating system and number
///   of logical processors, when `dart:io` can tell;
/// - `microbench`, this package's version;
/// - `asserts`, `on` or `off` (see [assertsEnabled]);
/// - `timer`, the timer's resolution, such as `100 ns` (see
///   [timerResolution]), when it can be measured;
/// - `commit`, the commit the `microbench` runner measured, when it ran in
///   a git repository (see [commitVariable]);
/// - `program`, the program the `microbench` runner ran (see
///   [runnerProgram]), by which `--baseline` and `--update` tell the tables
///   of several programs in one file apart;
/// - `summary`, the line that ends a report (see `describeEnvironment`),
///   when `dart:io` can tell;
/// - `time`, the UTC time.
///
/// `microbench diff` warns when two runs differ in runtime, Dart version or
/// operating system, since their times are then not comparable.
Map<String, String> currentEnvironment() {
  final timer = timerResolution();
  final commit = platform.environmentVariable(commitVariable) ?? _definedCommit;
  final program = runnerProgram();
  return {
    'runtime': detectRuntime(),
    ...platform.describe(),
    'microbench': packageVersion,
    'asserts': assertsEnabled() ? 'on' : 'off',
    if (timer != null) 'timer': '$timer ns',
    if (commit.isNotEmpty) 'commit': commit,
    if (program != null) 'program': program,
    if (platform.environmentLine() case final line?) 'summary': line,
    'time': DateTime.now().toUtc().toIso8601String(),
  };
}

/// The microbench version that measured a table saved with [environment],
/// as [majorMinor]: `0.9 or older` for one saved before microbench recorded
/// it, which it does since 0.10.
String measuredBy(Map<String, String> environment) =>
    switch (environment['microbench']) {
      final version? => majorMinor(version),
      _ => '0.9 or older',
    };

/// Whether asserts run, as they do in tests and in `dart run
/// --enable-asserts`, which makes code slower than in a release build.
bool assertsEnabled() {
  var enabled = false;
  assert(enabled = true);
  return enabled;
}

/// The resolution of [Stopwatch] in whole nanoseconds, at least 1: the
/// smallest step between two of its readings (see [smallestStep]). `null`
/// when it does not move at all for about 20 ms.
int? timerResolution() {
  final watch = Stopwatch()..start();
  final step = smallestStep(() => watch.elapsedTicks);
  if (step == null) return null;
  return math.max(1, (step * 1e9 / watch.frequency).round());
}

/// The smallest change of [read] seen in [tries] tries, each reading it
/// until it changes, at most [limit] times; `null` when it never changes.
int? smallestStep(int Function() read, {int tries = 5, int limit = 1 << 20}) {
  int? smallest;
  for (var t = 0; t < tries; t++) {
    final step = _nextStep(read, limit);
    if (step == null) return smallest;
    if (smallest == null || step < smallest) smallest = step;
  }
  return smallest;
}

/// How much [read] has moved when it first changes, within [limit] reads.
int? _nextStep(int Function() read, int limit) {
  final start = read();
  for (var i = 0; i < limit; i++) {
    final now = read();
    if (now != start) return now - start;
  }
  return null;
}
