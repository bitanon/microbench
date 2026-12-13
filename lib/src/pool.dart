// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'comparison.dart';
import 'measurement.dart';
import 'statistic.dart';

/// The zone key under which `runMain` puts the [PooledRuns] of the other
/// processes, for `runComparison` to merge into its cells.
const pooledRunsZoneKey = #microbench.pooled;

/// The cells of other runs of the same program, such as other processes,
/// found by their place: table title (and which table of that title),
/// group, row and column.
final class PooledRuns {
  /// Indexes the cells of [runs], each the tables of one run.
  PooledRuns(List<List<Comparison>> runs) {
    for (final run in runs) {
      final seen = <String?, int>{};
      for (final table in run) {
        final occurrence = seen[table.title] = (seen[table.title] ?? -1) + 1;
        for (final group in table.groups) {
          for (final row in group.rows) {
            for (var c = 0; c < table.columns.length; c++) {
              final m = row.cells[c];
              if (m == null) continue;
              _cells
                  .putIfAbsent(
                      _key(table.title, occurrence, group.name, row.name,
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
    String group,
    String row,
    String column,
    Measurement? measured,
  ) {
    if (measured == null) return null;
    final others = _cells[_key(title, occurrence, group, row, column)];
    if (others == null) return measured;
    return Measurement.pooled([measured, ...others]);
  }

  static String _key(String? title, int occurrence, String group, String row,
          String column) =>
      jsonEncode([title, occurrence, group, row, column]);
}

/// The zone key under which `runMain --update` puts the [SavedRun] it
/// brings up to date, for `runComparison` to measure only what it must.
const savedRunZoneKey = #microbench.update;

/// A saved run that `runMain --update` brings up to date, with its cells
/// found by their place like [PooledRuns].
///
/// A group is measured again, every row in every column, when the filter
/// matches one of its rows or this run lacks one of its cells (a skipped
/// cell counts as saved): its rows alternate in rounds, and its ratios
/// compare them, so a part of it measured alone would not compare fairly.
/// Every other group keeps its saved cells.
final class SavedRun {
  /// Indexes the cells of [tables]. A cell measured again replaces the
  /// saved one. Without [keepSaved], as in a process of another's
  /// `--processes`, the groups kept are left out: the parent reports them.
  SavedRun(this.tables, {this.keepSaved = true}) {
    final seen = <String?, int>{};
    for (final table in tables) {
      final occurrence = seen[table.title] = (seen[table.title] ?? -1) + 1;
      for (final group in table.groups) {
        for (final row in group.rows) {
          for (var c = 0; c < table.columns.length; c++) {
            _cells[PooledRuns._key(table.title, occurrence, group.name,
                row.name, table.columns[c])] = row.cells[c];
          }
        }
      }
    }
  }

  /// The saved tables.
  final List<Comparison> tables;

  /// Whether the groups not measured again are reported with their saved
  /// cells.
  final bool keepSaved;

  /// The cells measured so far: rows times columns of every group measured
  /// again, as `runMain` counts them for progress.
  int measuredCells = 0;

  final _cells = <String, Measurement?>{};
  final _seen = <String?, int>{};

  /// Starts the next table titled [title], and returns which table of that
  /// title it is, for the other methods.
  int table(String? title) => _seen[title] = (_seen[title] ?? -1) + 1;

  /// Whether this run lacks a cell of [rows] in [columns] of [group].
  bool lacks(String? title, int occurrence, String group, List<String> rows,
          List<String> columns) =>
      rows.any((row) => columns.any((column) => !_cells.containsKey(
          PooledRuns._key(title, occurrence, group, row, column))));

  /// The saved [group], with [rows] in [columns] in their order, summarized
  /// by [statistic] (see [summarizedBy]).
  ComparisonGroup group(String? title, int occurrence, String group,
          List<String> rows, List<String> columns, Statistic statistic) =>
      ComparisonGroup(group, [
        for (final row in rows)
          ComparisonRow(row, [
            for (final column in columns)
              switch (_cells[
                  PooledRuns._key(title, occurrence, group, row, column)]) {
                final m? => summarizedBy(m, statistic),
                null => null,
              },
          ]),
      ]);

  /// Where the tables were measured and [environment] differ, as
  /// `key (saved -> now)`, for the keys that make times incomparable:
  /// runtime, Dart version, operating system and number of processors.
  /// Keys either side lacks are left out.
  List<String> environmentChanges(Map<String, String> environment) => {
        for (final table in tables)
          for (final key in const ['runtime', 'dart', 'os', 'cpus'])
            if ((table.environment[key], environment[key])
                case (final saved?, final now?) when saved != now)
              '$key ($saved -> $now)',
      }.toList();
}
