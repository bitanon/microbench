// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'benchmark.dart';
import 'comparison.dart';
import 'deep_equals.dart';
import 'metric.dart';
import 'observer.dart';
import 'renderers.dart';
import 'run_comparison.dart';
import 'run_main.dart';
import 'settings.dart';

/// Set in the zone of a `microbench` body, which runs the declared benchmarks
/// itself when the body ends.
const microbenchZoneKey = #microbench.microbench;

typedef _Declared = ({String suite, String? column, Benchmark benchmark});

final _declared = <_Declared>[];
final _suites = <String>[];
var _scheduled = false;

/// Declares a suite: the benchmarks declared in [body], under [name], like
/// `package:test`'s `group`. Nested suites join their names with spaces.
/// The benchmarks of a suite are compared with the first one in it.
void suite(String name, void Function() body) {
  _suites.add(name);
  try {
    body();
  } finally {
    _suites.removeLast();
  }
}

/// Declares a benchmark of [run], like `package:test`'s `test`.
///
/// Declared benchmarks are measured together once `main` returns (or at the
/// end of a `microbench` body), and printed as one table with a suite per
/// [suite]:
///
/// ```dart
/// void main() {
///   suite('join 1000 words', () {
///     benchmark('join', () => words.join());
///     benchmark('StringBuffer', () => (StringBuffer()..writeAll(words)).toString());
///   });
/// }
/// ```
///
/// Give a [column] to measure one row over several inputs. Rows are matched
/// by name within a suite, and columns appear in the order first declared:
///
/// ```dart
/// for (final n in [16, 1024]) {
///   benchmark('loop', () => sumLoop(lists[n]!), column: '$n items');
///   benchmark('fold', () => sumFold(lists[n]!), column: '$n items');
/// }
/// ```
///
/// Parameters:
/// - [name]: the row label.
/// - [run]: the code to measure. Return its result, so it is not optimized
///   away. A [run] that returns a [Future] is awaited on every run.
/// - [size]: units processed per run, such as bytes; when every benchmark
///   sets it, the table shows throughput instead of runs per second.
/// - [column]: the column this run belongs to; by default the metric's.
/// - [setup], [teardown]: untimed code that runs before and after.
void benchmark(
  String name,
  FutureOr<Object?> Function() run, {
  int size = 0,
  String? column,
  FutureOr<void> Function()? setup,
  FutureOr<void> Function()? teardown,
}) {
  _declared.add((
    suite: _suites.join(' '),
    column: column,
    benchmark: ClosureBenchmark(name, run,
        size: size, setup: setup, teardown: teardown),
  ));
  if (_scheduled || Zone.current[microbenchZoneKey] == true) return;
  _scheduled = true;
  Timer.run(() {
    _scheduled = false;
    if (_declared.isNotEmpty) microbench(const [], () {});
  });
}

/// Runs [body], which counts cells (see [cellCountZoneKey]), and then
/// forgets the benchmarks it declared, keeping those declared before it:
/// the body declares them again when it runs for real.
Future<void> countingDeclared(Future<void> Function() body) async {
  final before = _declared.length;
  try {
    await body();
  } finally {
    _declared.removeRange(before, _declared.length);
  }
}

/// Measures every benchmark declared so far, and returns the tables.
///
/// Suites that use the same metric and the same columns share a table; a
/// metric is throughput when every benchmark of the suite sets a `size`,
/// otherwise runs per second.
///
/// Throws:
/// - [ArgumentError] if a suite declares two runs with the same name and
///   column.
Future<List<Comparison>> runDeclared() async {
  final declared = List.of(_declared);
  // Counting cells first, they are measured after: keep them.
  if (Zone.current[cellCountZoneKey] == null) _declared.clear();
  // Suite name -> its declarations, in order.
  final bySuite = <String, List<_Declared>>{};
  for (final d in declared) {
    bySuite
        .putIfAbsent(d.suite.isEmpty ? 'Benchmarks' : d.suite, () => [])
        .add(d);
  }
  // Suites that share a metric and columns share a table.
  final tables = <({
    Metric metric,
    List<String> columns,
    Map<String, Map<String, List<Benchmark?>>> suites,
  })>[];
  for (final MapEntry(key: suite, value: declarations) in bySuite.entries) {
    final metric = declarations.every((d) => d.benchmark.size > 0)
        ? Metric.throughput
        : Metric.rate;
    final columns = <String>[];
    // Row name -> one benchmark per column.
    final rows = <String, List<Benchmark?>>{};
    for (final d in declarations) {
      final column = d.column ?? metric.name;
      var c = columns.indexOf(column);
      if (c < 0) {
        c = columns.length;
        columns.add(column);
      }
      final cells = rows.putIfAbsent(d.benchmark.name, () => []);
      while (cells.length <= c) {
        cells.add(null);
      }
      if (cells[c] != null) {
        throw ArgumentError.value('$suite / ${d.benchmark.name} / $column',
            'benchmark', 'is declared twice');
      }
      cells[c] = d.benchmark;
    }
    final table = tables
        .where((t) => t.metric == metric && deepEquals(t.columns, columns));
    if (table.isEmpty) {
      tables.add((metric: metric, columns: columns, suites: {suite: rows}));
    } else {
      table.first.suites[suite] = rows;
    }
  }
  final settings = RunSettings.current;
  return [
    for (final (:metric, :columns, :suites) in tables)
      await compareTable(
        columns: columns,
        suites: {
          for (final MapEntry(key: suite, value: rows) in suites.entries)
            suite: (c) => [
                  for (final MapEntry(key: name, value: cells) in rows.entries)
                    (c < cells.length ? cells[c] : null) ??
                        SkippedBenchmark(name),
                ],
        },
        metric: metric,
        out: settings.sink,
        renderer: settings.renderer ?? const TextRenderer(),
      ),
  ];
}
