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
/// For each entry of [suites], in order, the builder is called once per
/// column with the column index and returns that column's benchmarks, one per
/// row. Builders run only when their suite is measured, so large inputs can
/// be freed between suites. Every column of a suite must return the same
/// number of benchmarks; row names come from the first column. Return a
/// [SkippedBenchmark] to leave a cell empty.
///
/// The benchmarks of one column are measured together, in alternating
/// rounds. When [out] is given, the table is written to it with
/// [renderer] as it is measured: the header first, then each suite as soon
/// as it finishes.
///
/// Arguments left `null` come from [RunSettings.current], which also
/// filters rows and receives the finished table. Each measured cell records
/// when it finished (see [Measurement.measuredAt]).
///
/// Under `microbench --update`, the filter picks suites rather than rows: a
/// suite is measured whole when the filter matches one of its rows or the
/// saved run lacks one of its cells, and every other suite shows its saved
/// cells without being measured.
///
/// Parameters:
/// - [columns]: the column headers.
/// - [suites]: suite name to per-column benchmark builder.
/// - [title]: an optional heading.
/// - [suiteHeader], [rowHeader]: headers of the two label columns.
/// - [metric]: what the cells rank by, written in the units of
///   [RunSettings.units] and [RunSettings.timeUnit] (see
///   [Metric.inUnits]).
/// - [baseline]: row index others are compared with in Markdown, HTML and
///   CSV (see [Comparison.baseline]); `null` for no ratios.
/// - [alpha]: the significance level that sets
///   [ComparisonCell.isSimilar]; `null` for no test.
/// - [options]: timing parameters for every benchmark.
/// - [verify]: check that the rows of each suite and column return equal
///   results before measuring them.
/// - [out]: where to stream the rendered table.
/// - [renderer]: the output format for [out]; by default the one of
///   [RunSettings.renderer], else text. A [RichRenderer] from the settings
///   writes only to [RunSettings.out]: an [out] of the caller's gets text.
/// - [onMeasure]: called after each cell, for progress reporting.
///
/// Throws:
/// - [ArgumentError] if the columns of a suite differ in row count.
/// - [ResultMismatchError] if [verify] is set and results differ.
///
/// {@category Comparing}
Future<Comparison> compareTable({
  required List<String> columns,
  required Map<String, List<Benchmark> Function(int column)> suites,
  String? title,
  String suiteHeader = 'Benchmark',
  String rowHeader = 'Variant',
  Metric metric = Metric.throughput,
  int? baseline = 0,
  double? alpha = 0.05,
  MeasureOptions? options,
  bool? verify,
  StringSink? out,
  Renderer? renderer,
  void Function(String suite, Benchmark benchmark, int column, Measurement?)?
      onMeasure,
}) async {
  final settings = RunSettings.current;
  final opts = options ?? settings.options ?? MeasureOptions.standard;
  final check = verify ?? settings.verify;
  final sink = out ?? settings.out;
  final format = renderer ??
      switch (settings.renderer) {
        // A terminal's table goes only to the run's own output, not to a
        // sink of the caller's, which may be a file.
        RichRenderer() when out != null => const TextRenderer(),
        final settled => settled ?? const TextRenderer(),
      };
  final table = Comparison(
    columns: columns,
    title: title,
    suiteHeader: suiteHeader,
    rowHeader: rowHeader,
    metric: metric.inUnits(bytes: settings.units, time: settings.timeUnit),
    baseline: baseline,
    alpha: alpha,
    environment: currentEnvironment(),
  );
  // Under `microbench --update`, the saved run to bring up to date.
  final saved = Zone.current[savedRunZoneKey] as SavedRun?;
  final savedOccurrence = saved?.table(title) ?? 0;
  bool remeasures(String suite, List<String> rows) =>
      (settings.filter != null &&
          rows.any((row) => settings.includes(title, suite, row))) ||
      saved!.lacks(title, savedOccurrence, suite, rows, columns);
  // Planning: the rows column 0 would measure. Every column has the same
  // rows, so only column 0 is built.
  if (Zone.current[plannedRowsZoneKey] case final PlannedRows plan) {
    if (columns.isEmpty) return table;
    for (final entry in suites.entries) {
      final names = [for (final b in entry.value(0)) b.name];
      final kept = saved == null
          ? [
              for (final name in names)
                if (settings.includes(title, entry.key, name)) name,
            ]
          : remeasures(entry.key, names)
              ? names
              : const <String>[];
      plan(title, entry.key, kept, columns.length);
    }
    return table;
  }
  // Under `microbench --processes`, the other processes' cells to pool with.
  final pool = Zone.current[pooledRunsZoneKey] as PooledRuns?;
  final occurrence = pool?.table(title) ?? 0;
  final observer = currentRunObserver();
  sink?.write(format.header(table));
  for (final entry in suites.entries) {
    // Under `--update`, a suite not measured again keeps its saved cells,
    // or is left out by a process of another's `--processes`.
    List<Benchmark>? first;
    if (saved != null && columns.isNotEmpty) {
      first = entry.value(0);
      final rows = [for (final b in first) b.name];
      if (!remeasures(entry.key, rows)) {
        if (saved.keepSaved) {
          final suite = saved.suite(
              title, savedOccurrence, entry.key, rows, columns, opts.statistic);
          table.suites.add(suite);
          sink?.write(format.suite(table, suite));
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
          'Suite "${entry.key}" has ${benchmarks.length} benchmarks in column '
              '$c but ${names.length} in column 0',
          'suites',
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
        final m = pool == null
            ? measured
            : pool.cell(
                title, occurrence, entry.key, row, columns[c], measured);
        cells[i][c] = m;
        onMeasure?.call(entry.key, picked[i], c, m);
        observer?.cellDone(row);
      }
    }
    if (keep.isEmpty && names.isNotEmpty) continue;
    final suite = ComparisonSuite(
      entry.key,
      [
        for (var i = 0; i < keep.length; i++)
          ComparisonRow(names[keep[i]], cells[i]),
      ],
      baseline: baseline != null && keep.length != names.length
          ? keep.indexOf(baseline)
          : null,
    );
    table.suites.add(suite);
    sink?.write(format.suite(table, suite));
  }
  sink?.write(format.footer(table));
  settings.onComparison?.call(table);
  return table;
}
