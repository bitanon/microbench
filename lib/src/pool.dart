// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'comparison.dart';
import 'environment.dart';
import 'measurement.dart';
import 'statistic.dart';

/// The zone key under which `microbench` puts the [PooledRuns] of the other
/// processes, for `compareTable` to merge into its cells.
const pooledRunsZoneKey = #microbench.pooled;

/// The cells of other runs of the same program, such as other processes,
/// found by their place: table title (and which table of that title),
/// suite, row and column.
final class PooledRuns {
  /// Indexes the cells of [runs], each the tables of one run.
  PooledRuns(List<List<Comparison>> runs) {
    for (final run in runs) {
      final seen = <String?, int>{};
      for (final table in run) {
        final occurrence = seen[table.title] = (seen[table.title] ?? -1) + 1;
        for (final suite in table.suites) {
          for (final row in suite.rows) {
            for (var c = 0; c < table.columns.length; c++) {
              final m = row.cells[c];
              if (m == null) continue;
              _cells
                  .putIfAbsent(
                      _key(table.title, occurrence, suite.name, row.name,
                          table.columns[c]),
                      () => [])
                  .add(m);
            }
          }
        }
      }
    }
  }

  final _cells = <String, List<Measurement>>{};
  final _seen = <String?, int>{};

  /// Starts the next table titled [title], and returns which table of that
  /// title it is, for [cell].
  int table(String? title) => _seen[title] = (_seen[title] ?? -1) + 1;

  /// [measured] pooled with the other runs' cells at the same place (see
  /// [Measurement.pooled]); [measured] itself when they have none, and
  /// `null` when it is `null` (a skipped cell).
  Measurement? cell(
    String? title,
    int occurrence,
    String suite,
    String row,
    String column,
    Measurement? measured,
  ) {
    if (measured == null) return null;
    final others = _cells[_key(title, occurrence, suite, row, column)];
    if (others == null) return measured;
    return Measurement.pooled([measured, ...others]);
  }

  static String _key(String? title, int occurrence, String suite, String row,
          String column) =>
      jsonEncode([title, occurrence, suite, row, column]);
}

/// The tables of the last of [runs], each the tables one process of the same
/// program saved, with every cell pooled with the other runs' cells at the
/// same place (see [PooledRuns.cell]), as the last process of `--processes`
/// pools them while it measures. Empty when [runs] is.
List<Comparison> poolRuns(List<List<Comparison>> runs) {
  if (runs.isEmpty) return const [];
  final others = PooledRuns(runs.sublist(0, runs.length - 1));
  return [
    for (final table in runs.last) _pooledTable(table, others),
  ];
}

/// [table] with each cell pooled with those of [others].
Comparison _pooledTable(Comparison table, PooledRuns others) {
  final occurrence = others.table(table.title);
  return Comparison(
    columns: table.columns,
    title: table.title,
    suiteHeader: table.suiteHeader,
    rowHeader: table.rowHeader,
    metric: table.metric,
    baseline: table.baseline,
    alpha: table.alpha,
    environment: table.environment,
    suites: [
      for (final suite in table.suites)
        ComparisonSuite(
          suite.name,
          [
            for (final row in suite.rows)
              ComparisonRow(row.name, [
                for (var c = 0; c < row.cells.length; c++)
                  others.cell(table.title, occurrence, suite.name, row.name,
                      table.columns[c], row.cells[c]),
              ]),
          ],
          baseline: suite.baseline,
        ),
    ],
  );
}

/// Whether [table], from a saved run, was measured by [program], the name
/// the `microbench` runner gives the program running now (see
/// `runnerProgram`). When the table or this program has no name, as for a
/// run saved before microbench recorded programs or a program started
/// without the runner, [otherwise] decides.
bool isProgramTable(Comparison table, String? program, bool otherwise) =>
    switch ((table.environment['program'], program)) {
      (final saved?, final now?) => saved == now,
      _ => otherwise,
    };

/// [tables] in place of those of [saved] that the same program measured
/// (see [isProgramTable]), or else that have one of their titles, where the
/// first of them was; the other tables of [saved] are kept in their order.
/// [tables] go last when [saved] has none of theirs.
List<Comparison> replaceProgramTables(
    List<Comparison> saved, List<Comparison> tables, String? program) {
  final titles = {for (final t in tables) t.title};
  final merged = <Comparison>[];
  var placed = false;
  for (final table in saved) {
    if (!isProgramTable(table, program, titles.contains(table.title))) {
      merged.add(table);
    } else if (!placed) {
      merged.addAll(tables);
      placed = true;
    }
  }
  if (!placed) merged.addAll(tables);
  return merged;
}

/// The zone key under which `microbench --update` puts the [SavedRun] it
/// brings up to date, for `compareTable` to measure only what it must.
const savedRunZoneKey = #microbench.update;

/// A saved run that `microbench --update` brings up to date, with its cells
/// found by their place like [PooledRuns].
///
/// A suite is measured again, every row in every column, when the filter
/// matches one of its rows or this run lacks one of its cells (a skipped
/// cell counts as saved): its rows alternate in rounds, and its ratios
/// compare them, so a part of it measured alone would not compare fairly.
/// Every other suite keeps its saved cells.
final class SavedRun {
  /// Indexes the cells of [tables]. A cell measured again replaces the
  /// saved one. Without [keepSaved], as in a process of another's
  /// `--processes`, the suites kept are left out: the parent reports them.
  SavedRun(this.tables, {this.keepSaved = true}) {
    final seen = <String?, int>{};
    for (final table in tables) {
      final occurrence = seen[table.title] = (seen[table.title] ?? -1) + 1;
      for (final suite in table.suites) {
        for (final row in suite.rows) {
          for (var c = 0; c < table.columns.length; c++) {
            _cells[PooledRuns._key(table.title, occurrence, suite.name,
                row.name, table.columns[c])] = row.cells[c];
          }
        }
      }
    }
  }

  /// The saved tables.
  final List<Comparison> tables;

  /// Whether the suites not measured again are reported with their saved
  /// cells.
  final bool keepSaved;

  /// The cells measured so far: rows times columns of every suite measured
  /// again, as `microbench` counts them for progress.
  int measuredCells = 0;

  final _cells = <String, Measurement?>{};
  final _seen = <String?, int>{};

  /// Starts the next table titled [title], and returns which table of that
  /// title it is, for the other methods.
  int table(String? title) => _seen[title] = (_seen[title] ?? -1) + 1;

  /// Whether this run lacks a cell of [rows] in [columns] of [suite].
  bool lacks(String? title, int occurrence, String suite, List<String> rows,
          List<String> columns) =>
      rows.any((row) => columns.any((column) => !_cells.containsKey(
          PooledRuns._key(title, occurrence, suite, row, column))));

  /// The saved [suite], with [rows] in [columns] in their order, summarized
  /// by [statistic] (see [summarizedBy]).
  ComparisonSuite suite(String? title, int occurrence, String suite,
          List<String> rows, List<String> columns, Statistic statistic) =>
      ComparisonSuite(suite, [
        for (final row in rows)
          ComparisonRow(row, [
            for (final column in columns)
              switch (_cells[
                  PooledRuns._key(title, occurrence, suite, row, column)]) {
                final m? => summarizedBy(m, statistic),
                null => null,
              },
          ]),
      ]);

  /// Where the tables were measured and [environment] differ, as
  /// `key (saved -> now)`, for the keys that make times incomparable:
  /// runtime, Dart version, operating system, number of processors, and
  /// the microbench major and minor version (see [measuredBy]), which may
  /// measure differently. Keys either side lacks are left out, but a table
  /// saved before microbench recorded its version differs from any.
  List<String> environmentChanges(Map<String, String> environment) => {
        for (final table in tables) ...[
          for (final key in const ['runtime', 'dart', 'os', 'cpus'])
            if ((table.environment[key], environment[key])
                case (final saved?, final now?) when saved != now)
              '$key ($saved -> $now)',
          if (environment.containsKey('microbench') &&
              measuredBy(table.environment) != measuredBy(environment))
            'microbench (${measuredBy(table.environment)} -> '
                '${measuredBy(environment)})',
        ],
      }.toList();
}
