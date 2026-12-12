// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'benchmark.dart';
import 'comparison.dart';
import 'engine.dart';
import 'environment.dart';
import 'measurement.dart';
import 'metric.dart';
import 'observer.dart';
import 'options.dart';
import 'pool.dart';
import 'renderers.dart';
import 'settings.dart';

/// Measures a comparison table and returns it.
///
/// For each entry of [groups], in order, the builder is called once per
/// column with the column index and returns that column's benchmarks, one per
/// row. Builders run only when their group is measured, so large inputs can
/// be freed between groups. Every column of a group must return the same
/// number of benchmarks; row names come from the first column. Return a
/// [SkippedBenchmark] to leave a cell empty.
///
/// The benchmarks of one column are measured together with [measureAll], in
/// alternating rounds. When [out] is given, the table is written to it with
/// [renderer] as it is measured: the header first, then each group as soon
/// as it finishes.
///
/// Arguments left `null` come from [BenchmarkSettings.current], which also
/// filters rows and receives the finished table. Each measured cell records
/// when it finished (see [Measurement.measuredAt]).
///
/// Under `runMain --update`, the filter picks groups rather than rows: a
/// group is measured whole when the filter matches one of its rows or the
/// saved run lacks one of its cells, and every other group shows its saved
/// cells without being measured.
///
/// Parameters:
/// - [columns]: the column headers.
/// - [groups]: group name to per-column benchmark builder.
/// - [title]: an optional heading.
/// - [groupHeader], [rowHeader]: headers of the two label columns.
/// - [metric]: what the cells rank by.
/// - [baseline]: row index others are compared with; `null` for no ratios.
/// - [alpha]: the significance level that sets
///   [ComparisonCell.isSimilar]; `null` for no test.
/// - [options]: timing parameters for every benchmark.
/// - [verify]: check that the rows of each group and column return equal
///   results before measuring them.
/// - [out]: where to stream the rendered table.
/// - [renderer]: the output format for [out]; Markdown by default.
/// - [onMeasure]: called after each cell, for progress reporting.
///
/// Throws:
/// - [ArgumentError] if the columns of a group differ in row count.
/// - [OutputMismatchError] if [verify] is set and results differ.
Future<Comparison> runComparison({
  required List<String> columns,
  required Map<String, List<Benchmark> Function(int column)> groups,
  String? title,
  String groupHeader = 'Benchmark',
  String rowHeader = 'Variant',
  Metric metric = Metric.throughput,
  int? baseline = 0,
  double? alpha = 0.05,
  BenchmarkOptions? options,
  bool? verify,
  StringSink? out,
  TableRenderer? renderer,
  void Function(String group, Benchmark benchmark, int column, Measurement?)?
      onMeasure,
}) async {
  final settings = BenchmarkSettings.current;
  final opts = options ?? settings.options ?? BenchmarkOptions.standard;
  final check = verify ?? settings.verify;
  final sink = out ?? settings.out;
  final format = renderer ?? settings.renderer ?? const MarkdownTableRenderer();
  final table = Comparison(
    columns: columns,
    title: title,
    groupHeader: groupHeader,
    rowHeader: rowHeader,
    metric: metric,
    baseline: baseline,
    alpha: alpha,
    environment: currentEnvironment(),
  );
  // Under `runMain --update`, the saved run to bring up to date.
  final saved = Zone.current[savedRunZoneKey] as SavedRun?;
  final savedOccurrence = saved?.table(title) ?? 0;
  bool remeasures(String group, List<String> rows) =>
      (settings.filter != null &&
          rows.any((row) => settings.includes(title, group, row))) ||
      saved!.lacks(title, savedOccurrence, group, rows, columns);
  // Counting: the rows column 0 would measure, times the columns. Every
  // column has the same rows, so only column 0 is built.
  if (Zone.current[cellCountZoneKey] case final void Function(int) count) {
    if (columns.isEmpty) return table;
    for (final entry in groups.entries) {
      final names = [for (final b in entry.value(0)) b.name];
      final kept = saved == null
          ? names.where((name) => settings.includes(title, entry.key, name))
          : remeasures(entry.key, names)
              ? names
              : const <String>[];
      count(kept.length * columns.length);
    }
    return table;
  }
  // Under `runMain --processes`, the other processes' cells to pool with.
  final pool = Zone.current[pooledRunsZoneKey] as PooledRuns?;
  final occurrence = pool?.table(title) ?? 0;
  final observer = currentRunObserver();
  sink?.write(format.header(table));
  for (final entry in groups.entries) {
    // Under `--update`, a group not measured again keeps its saved cells,
    // or is left out by a process of another's `--processes`.
    List<Benchmark>? first;
    if (saved != null && columns.isNotEmpty) {
      first = entry.value(0);
      final rows = [for (final b in first) b.name];
      if (!remeasures(entry.key, rows)) {
        if (saved.keepSaved) {
          final group = saved.group(
              title, savedOccurrence, entry.key, rows, columns, opts.statistic);
          table.groups.add(group);
          sink?.write(format.group(table, group));
        }
        continue;
      }
      saved.measuredCells += rows.length * columns.length;
    }
    var keep = <int>[];
    var cells = <List<Measurement?>>[];
    var names = <String>[];
    for (var c = 0; c < columns.length; c++) {
      final benchmarks = c == 0 ? first ?? entry.value(0) : entry.value(c);
      if (c == 0) {
        names = [for (final b in benchmarks) b.name];
        keep = [
          for (var r = 0; r < benchmarks.length; r++)
            if (saved != null || settings.includes(title, entry.key, names[r]))
              r,
        ];
        cells = [
          for (final _ in keep) List<Measurement?>.filled(columns.length, null),
        ];
      } else if (benchmarks.length != names.length) {
        throw ArgumentError(
          'Group "${entry.key}" has ${benchmarks.length} benchmarks in column '
              '$c but ${names.length} in column 0',
          'groups',
        );
      }
      final picked = [for (final r in keep) benchmarks[r]];
      if (picked.isEmpty) continue;
      observer?.cellsStarting(
          title, entry.key, columns[c], [for (final r in keep) names[r]]);
      final results = await measureAll(picked, options: opts, verify: check);
      final at = DateTime.now().toUtc();
      for (var i = 0; i < picked.length; i++) {
        final row = names[keep[i]];
        final measured = switch (results[i]) {
          final m? => measuredAtTime(m, at),
          null => null,
        };
        var m = pool == null
            ? measured
            : pool.cell(
                title, occurrence, entry.key, row, columns[c], measured);
        if (saved != null && saved.keepSaved) {
          m = saved.merged(
              title, savedOccurrence, entry.key, row, columns[c], m);
        }
        cells[i][c] = m;
        onMeasure?.call(entry.key, picked[i], c, m);
        observer?.cellDone(row);
      }
    }
    if (keep.isEmpty && names.isNotEmpty) continue;
    final group = ComparisonGroup(
      entry.key,
      [
        for (var i = 0; i < keep.length; i++)
          ComparisonRow(names[keep[i]], cells[i]),
      ],
      baseline: baseline != null && keep.length != names.length
          ? keep.indexOf(baseline)
          : null,
    );
    table.groups.add(group);
    sink?.write(format.group(table, group));
  }
  sink?.write(format.footer(table));
  settings.onComparison?.call(table);
  return table;
}
