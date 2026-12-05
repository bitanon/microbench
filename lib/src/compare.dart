// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'bench/bench.dart';
import 'core/format.dart';
import 'core/metric.dart';
import 'core/options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderer/renderer.dart';
import 'settings.dart';
import 'table/table.dart';

/// Compares closures that do the same work, and prints a table.
///
/// The first entry of [variants] is the baseline; the others show how many
/// times faster or slower they are, or `≈` when the difference is not
/// significant. A closure that returns a [Future] is awaited on every run.
///
/// ```dart
/// await compare('join', {
///   'StringBuffer': () => (StringBuffer()..writeAll(parts)).toString(),
///   'join': () => parts.join(),
/// }, verify: true);
/// ```
///
/// Arguments left `null` come from [BenchmarkSettings.current]; the table
/// goes to standard output as text by default.
///
/// Parameters:
/// - [name]: the label of the comparison.
/// - [variants]: label to closure; return the result so it is not
///   optimized away.
/// - [size]: units each closure processes per run, such as bytes.
/// - [metric]: throughput when [size] is set, otherwise runs per second.
/// - [options]: timing parameters.
/// - [verify]: check first that all closures return equal results.
/// - [alpha]: the significance level; `null` to show every ratio.
/// - [out]: where the table goes.
/// - [renderer]: the output format.
///
/// Throws:
/// - [OutputMismatchError] if [verify] is set and results differ.
Future<Comparison> compare(
  String name,
  Map<String, FutureOr<Object?> Function()> variants, {
  int size = 0,
  Metric? metric,
  BenchmarkOptions? options,
  bool? verify,
  double? alpha = 0.05,
  StringSink? out,
  TableRenderer? renderer,
}) {
  final m = metric ?? (size > 0 ? Metric.throughput : Metric.rate);
  return _run(
    columns: [m.name],
    group: name,
    rows: (c) => [
      for (final e in variants.entries)
        closureBenchmark(e.key, e.value, size: size),
    ],
    metric: m,
    options: options,
    verify: verify,
    alpha: alpha,
    out: out,
    renderer: renderer,
  );
}

/// Compares closures that do the same work across several inputs, and
/// prints a table with one column per input.
///
/// Each closure in [variants] receives one of [cases] per run. Build the
/// inputs before calling, so building them is not measured. The first
/// variant is the baseline.
///
/// ```dart
/// final inputs = [for (final n in [16, 1024, 65536]) Uint8List(n)];
/// await matrix('checksum',
///   cases: inputs,
///   size: (data) => data.length,
///   variants: {
///     'loop': (data) => sumLoop(data),
///     'fold': (data) => data.fold<int>(0, (a, b) => a + b),
///   },
/// );
/// ```
///
/// Parameters:
/// - [name]: the label of the comparison.
/// - [cases]: the inputs, one column each.
/// - [variants]: label to closure over one input.
/// - [label]: the column header for an input; [formatSize] of its [size]
///   when [size] is given, otherwise the input's `toString()`.
/// - [size]: units an input represents, such as its length in bytes.
/// - [metric]: throughput when [size] is given, otherwise runs per second.
/// - [options], [verify], [alpha], [out], [renderer]: as for [compare].
///
/// Throws:
/// - [OutputMismatchError] if [verify] is set and results differ.
Future<Comparison> matrix<T>(
  String name, {
  required List<T> cases,
  required Map<String, FutureOr<Object?> Function(T input)> variants,
  String Function(T input)? label,
  int Function(T input)? size,
  Metric? metric,
  BenchmarkOptions? options,
  bool? verify,
  double? alpha = 0.05,
  StringSink? out,
  TableRenderer? renderer,
}) {
  final sizeOf = size ?? (T input) => 0;
  final labelOf = label ??
      (size == null
          ? (T input) => '$input'
          : (T input) => formatSize(sizeOf(input)));
  return _run(
    columns: [for (final c in cases) labelOf(c)],
    group: name,
    rows: (c) {
      final input = cases[c];
      return [
        for (final e in variants.entries)
          closureBenchmark(e.key, () => e.value(input), size: sizeOf(input)),
      ];
    },
    metric: metric ?? (size != null ? Metric.throughput : Metric.rate),
    options: options,
    verify: verify,
    alpha: alpha,
    out: out,
    renderer: renderer,
  );
}

Future<Comparison> _run({
  required List<String> columns,
  required String group,
  required List<Benchmark> Function(int column) rows,
  required Metric metric,
  required BenchmarkOptions? options,
  required bool? verify,
  required double? alpha,
  required StringSink? out,
  required TableRenderer? renderer,
}) {
  final settings = BenchmarkSettings.current;
  return runComparison(
    columns: columns,
    groups: {group: rows},
    metric: metric,
    options: options,
    verify: verify,
    alpha: alpha,
    out: out ?? settings.out ?? platform.standardOutput(),
    renderer: renderer ?? settings.renderer ?? const TextTableRenderer(),
  );
}
