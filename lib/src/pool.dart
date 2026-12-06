// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'comparison.dart';
import 'measurement.dart';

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

/// Pools the tables of several runs of the same program into one set of
/// tables: each cell gets the samples of every run that measured it (see
/// [Measurement.pooled]). The first run gives the tables, groups, rows and
/// columns; cells only other runs measured are left out.
///
/// Throws:
/// - [ArgumentError] if a cell to pool has no samples.
List<Comparison> poolComparisons(List<List<Comparison>> runs) {
  if (runs.isEmpty) return [];
  final others = PooledRuns(runs.sublist(1));
  return [
    for (final table in runs.first) _pool(table, others),
  ];
}

Comparison _pool(Comparison table, PooledRuns others) {
  final occurrence = others.table(table.title);
  return Comparison(
    columns: table.columns,
    title: table.title,
    groupHeader: table.groupHeader,
    rowHeader: table.rowHeader,
    metric: table.metric,
    baseline: table.baseline,
    alpha: table.alpha,
    environment: table.environment,
    groups: [
      for (final group in table.groups)
        ComparisonGroup(
          group.name,
          [
            for (final row in group.rows)
              ComparisonRow(row.name, [
                for (var c = 0; c < table.columns.length; c++)
                  others.cell(table.title, occurrence, group.name, row.name,
                      table.columns[c], row.cells[c]),
              ]),
          ],
          baseline: group.baseline,
        ),
    ],
  );
}
