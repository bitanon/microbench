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

/// Set in the zone of a `runMain` body, which runs the declared benchmarks
/// itself when the body ends.
const runMainZoneKey = #microbench.runMain;

typedef _Declared = ({String group, String? column, Benchmark benchmark});

final _declared = <_Declared>[];
final _groups = <String>[];
var _scheduled = false;

/// Groups the benchmarks declared in [body] under [name], like
/// `package:test`'s `group`. Nested groups join their names with spaces.
/// The benchmarks of a group are compared with the first one in it.
void group(String name, void Function() body) {
  _groups.add(name);
  try {
    body();
  } finally {
    _groups.removeLast();
  }
}

/// Declares a benchmark of [run], like `package:test`'s `test`.
///
/// Declared benchmarks are measured together once `main` returns (or at the
/// end of a `runMain` body), and printed as one table with a group per
/// [group]:
///
/// ```dart
/// void main() {
///   group('join 1000 words', () {
///     benchmark('join', () => words.join());
///     benchmark('StringBuffer', () => (StringBuffer()..writeAll(words)).toString());
///   });
/// }
/// ```
///
/// Give a [column] to measure one row over several inputs. Rows are matched
/// by name within a group, and columns appear in the order first declared:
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
    group: _groups.join(' '),
    column: column,
    benchmark: ClosureBenchmark(name, run,
        size: size, setup: setup, teardown: teardown),
  ));
  if (_scheduled || Zone.current[runMainZoneKey] == true) return;
  _scheduled = true;
  Timer.run(() {
    _scheduled = false;
    if (_declared.isNotEmpty) runMain(const [], () {});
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
/// Groups that use the same metric and the same columns share a table; a
/// metric is throughput when every benchmark of the group sets a `size`,
/// otherwise runs per second.
///
/// Throws:
/// - [ArgumentError] if a group declares two runs with the same name and
///   column.
Future<List<Comparison>> runDeclared() async {
  final declared = List.of(_declared);
  // Counting cells first, they are measured after: keep them.
  if (Zone.current[cellCountZoneKey] == null) _declared.clear();
  // Group name -> its declarations, in order.
  final byGroup = <String, List<_Declared>>{};
  for (final d in declared) {
    byGroup
        .putIfAbsent(d.group.isEmpty ? 'Benchmarks' : d.group, () => [])
        .add(d);
  }
  // Groups that share a metric and columns share a table.
  final tables = <({
    Metric metric,
    List<String> columns,
    Map<String, Map<String, List<Benchmark?>>> groups,
  })>[];
  for (final MapEntry(key: group, value: declarations) in byGroup.entries) {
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
        throw ArgumentError.value('$group / ${d.benchmark.name} / $column',
            'benchmark', 'is declared twice');
      }
      cells[c] = d.benchmark;
    }
    final table = tables
        .where((t) => t.metric == metric && deepEquals(t.columns, columns));
    if (table.isEmpty) {
      tables.add((metric: metric, columns: columns, groups: {group: rows}));
    } else {
      table.first.groups[group] = rows;
    }
  }
  final settings = BenchmarkSettings.current;
  return [
    for (final (:metric, :columns, :groups) in tables)
      await runComparison(
        columns: columns,
        groups: {
          for (final MapEntry(key: group, value: rows) in groups.entries)
            group: (c) => [
                  for (final MapEntry(key: name, value: cells) in rows.entries)
                    (c < cells.length ? cells[c] : null) ??
                        SkippedBenchmark(name),
                ],
        },
        metric: metric,
        out: settings.sink,
        renderer: settings.renderer ?? const TextTableRenderer(),
      ),
  ];
}
