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

typedef _Declared = ({
  _Scope scope,
  String? column,
  ClosureBenchmark benchmark,
});

/// A suite, or the program outside any suite: its name, the scope it is
/// declared in, and its hooks.
final class _Scope {
  _Scope(this.name, this.parent);

  final String name;
  final _Scope? parent;
  final setups = <FutureOr<void> Function()>[];
  final teardowns = <FutureOr<void> Function()>[];
  final setupAlls = <FutureOr<void> Function()>[];
  final teardownAlls = <FutureOr<void> Function()>[];

  /// This scope's hook lists.
  List<List<FutureOr<void> Function()>> get hooks =>
      [setups, teardowns, setupAlls, teardownAlls];

  /// The scopes from the program's down to this one.
  List<_Scope> get chain {
    final scopes = <_Scope>[];
    for (_Scope? s = this; s != null; s = s.parent) {
      scopes.add(s);
    }
    return scopes.reversed.toList();
  }

  /// The suite names from the outermost, joined with spaces.
  String get path => [
        for (final s in chain)
          if (s.parent != null) s.name
      ].join(' ');
}

final _declared = <_Declared>[];

/// The scope that declarations go to: the innermost [suite] being declared,
/// else the program's.
var _scope = _Scope('', null);
var _scheduled = false;

/// Declares a suite: the benchmarks declared in [body], under [name], like
/// `package:test`'s `group`. Nested suites join their names with spaces.
/// The benchmarks of a suite are compared with the first one in it.
///
/// {@category Declaring}
void suite(String name, void Function() body) {
  final outer = _scope;
  _scope = _Scope(name, outer);
  try {
    body();
  } finally {
    _scope = outer;
  }
}

/// Runs [body] before each benchmark of the enclosing [suite] and the
/// suites in it, untimed, like `package:test`'s `setUp`. Outside any suite,
/// it runs before every benchmark the program declares.
///
/// The hooks of outer suites run first, then those of inner ones, each in
/// the order declared, then the benchmark's own `setup`. A hook applies to
/// the whole suite, wherever in it it is declared. [body] may return a
/// [Future], which is awaited.
///
/// The benchmarks of one column are all set up before any is measured, and
/// torn down after all are, so [body] runs once per benchmark and column,
/// not between runs. For a value the runs share, prefer [setupAll].
///
/// {@category Declaring}
void setup(FutureOr<void> Function() body) => _scope.setups.add(body);

/// Runs [body] after each benchmark of the enclosing [suite] and the suites
/// in it, untimed, like `package:test`'s `tearDown`. Outside any suite, it
/// runs after every benchmark the program declares.
///
/// The benchmark's own `teardown` runs first, then the hooks of inner
/// suites, then those of outer ones, each in reverse order of declaration.
/// [body] may return a [Future], which is awaited.
///
/// {@category Declaring}
void teardown(FutureOr<void> Function() body) => _scope.teardowns.add(body);

/// Runs [body] once, untimed, before the first benchmark of the enclosing
/// [suite] (or, outside any suite, of the program) is set up, like
/// `package:test`'s `setUpAll`. It never runs when no benchmark of the
/// suite is measured, for example when `--filter` selects none.
///
/// Outer suites run theirs first. [body] may return a [Future], which is
/// awaited.
///
/// {@category Declaring}
void setupAll(FutureOr<void> Function() body) => _scope.setupAlls.add(body);

/// Runs [body] once, untimed, after the last benchmark of the enclosing
/// [suite] (or, outside any suite, of the program) is torn down, like
/// `package:test`'s `tearDownAll`, if [setupAll] ran.
///
/// When `--filter` or `--update` leaves some of the suite's benchmarks out,
/// it runs when all the declared benchmarks have been measured. Suites
/// that land in different tables, because their metric or columns differ,
/// may have other suites measured between them. Inner suites run theirs
/// first, each in reverse order of declaration. [body] may return a
/// [Future], which is awaited.
///
/// {@category Declaring}
void teardownAll(FutureOr<void> Function() body) =>
    _scope.teardownAlls.add(body);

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
/// - [setup], [teardown]: untimed code that runs before and after, inside
///   the suite hooks (see the top-level [setup] and [teardown]).
///
/// {@category Declaring}
void benchmark(
  String name,
  FutureOr<Object?> Function() run, {
  int size = 0,
  String? column,
  FutureOr<void> Function()? setup,
  FutureOr<void> Function()? teardown,
}) {
  _declared.add((
    scope: _scope,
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

/// Runs [body], which finds the rows of a run (see [plannedRowsZoneKey]),
/// and then
/// forgets the benchmarks and the program's hooks it declared, keeping
/// those declared before it: the body declares them again when it runs for
/// real.
Future<void> countingDeclared(Future<void> Function() body) async {
  final before = _declared.length;
  final program = _scope;
  final hooks = [for (final list in program.hooks) list.length];
  try {
    await body();
  } finally {
    _declared.removeRange(before, _declared.length);
    for (final (i, list) in program.hooks.indexed) {
      list.removeRange(hooks[i], list.length);
    }
  }
}

/// The hooks of one measuring of the declared benchmarks: which suites
/// have started, and how many of their benchmarks are still to close.
final class _HookRun {
  _HookRun(Iterable<_Declared> declared) {
    for (final d in declared) {
      for (final s in d.scope.chain) {
        _left[s] = (_left[s] ?? 0) + 1;
      }
    }
  }

  final _left = <_Scope, int>{};

  /// Suites whose [setupAll] hooks ran, outer first.
  final _started = <_Scope>[];

  /// The benchmark of [d], run inside the hooks of its suites; itself when
  /// none of them has a hook.
  ClosureBenchmark wrap(_Declared d) {
    final chain = d.scope.chain;
    final b = d.benchmark;
    if (chain.every((s) => s.hooks.every((h) => h.isEmpty))) return b;
    return ClosureBenchmark(
      b.name,
      b.run,
      size: b.size,
      setup: () async {
        for (final s in chain) {
          if (_started.contains(s)) continue;
          _started.add(s);
          for (final hook in s.setupAlls) {
            await hook();
          }
        }
        for (final s in chain) {
          for (final hook in s.setups) {
            await hook();
          }
        }
        await b.setup?.call();
      },
      teardown: () async {
        await b.teardown?.call();
        for (final s in chain.reversed) {
          for (final hook in s.teardowns.reversed) {
            await hook();
          }
        }
        for (final s in chain.reversed) {
          final left = _left[s]! - 1;
          _left[s] = left;
          if (left == 0) await _finish(s);
        }
      },
    );
  }

  /// Runs the [teardownAll] hooks of [s], if its [setupAll] hooks ran.
  Future<void> _finish(_Scope s) async {
    if (!_started.remove(s)) return;
    for (final hook in s.teardownAlls.reversed) {
      await hook();
    }
  }

  /// Runs the [teardownAll] hooks of the suites that started but kept some
  /// benchmarks from being measured, inner first.
  Future<void> finish() async {
    for (final s in _started.reversed.toList()) {
      await _finish(s);
    }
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
  // Counting cells first, they are measured after: keep them, and the
  // program's hooks. Otherwise later declarations start afresh; these keep
  // their scopes.
  if (Zone.current[plannedRowsZoneKey] == null) {
    _declared.clear();
    _scope = _Scope('', null);
  }
  final hooks = _HookRun(declared);
  // Suite name -> its declarations, in order.
  final bySuite = <String, List<_Declared>>{};
  for (final d in declared) {
    final path = d.scope.path;
    bySuite.putIfAbsent(path.isEmpty ? 'Benchmarks' : path, () => []).add(d);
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
      cells[c] = hooks.wrap(d);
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
  try {
    return [
      for (final (:metric, :columns, :suites) in tables)
        await compareTable(
          columns: columns,
          suites: {
            for (final MapEntry(key: suite, value: rows) in suites.entries)
              suite: (c) => [
                    for (final MapEntry(key: name, value: cells)
                        in rows.entries)
                      (c < cells.length ? cells[c] : null) ??
                          SkippedBenchmark(name),
                  ],
          },
          metric: metric,
          out: settings.sink,
          // Rich on a terminal that shows ANSI escapes, when nothing picks
          // a format and the tables go to standard output.
          renderer: settings.renderer ??
              (settings.out == null ? terminalRenderer() : null) ??
              const TextRenderer(),
        ),
    ];
  } finally {
    await hooks.finish();
  }
}
