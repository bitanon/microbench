// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'comparison.dart';
import 'metric.dart';
import 'renderers.dart';

/// Renders a table in the Go benchmark format, which `benchstat` and other
/// tools read: `--format=gobench`.
///
/// The [header] writes a `key: value` line for each entry of
/// [Comparison.environment], and `Unit MB/s better=higher` for a table of
/// [Metric.throughput]. Each suite then names its statistic and writes one
/// line per sample of each cell:
///
/// ```text
/// BenchmarkTitle/suite/row/column 86 11627.9 ns/op 86 MB/s
/// ```
///
/// - The name joins the title, suite, row and column with `/`. Whitespace
///   and `/` inside a part become `_`, the first letter is made upper case,
///   and a name that ends in `-` and digits, which Go reads as a processor
///   count, gets a `_` appended. A column label such as `size=64` stays a
///   `key=value` part, which `benchstat` can group by.
/// - The count is the runs per sample, then the time of one run in
///   nanoseconds. A cell without samples writes one line with its time.
/// - `MB/s` (10⁶ bytes per second) follows for a table of
///   [Metric.throughput] when the cell has a size.
///
/// `benchstat` takes every sample as independent, so the interval it
/// prints is narrower than the margin microbench reports for a run of
/// several processes.
///
/// {@category Reporting}
class GoBenchRenderer extends Renderer {
  /// Creates a renderer.
  const GoBenchRenderer();

  @override
  String header(Comparison table) {
    final out = StringBuffer();
    for (final e in table.environment.entries) {
      out.writeln('${_configKey(e.key)}: ${e.value}');
    }
    if (_inBytes(table)) out.writeln('Unit MB/s better=higher');
    if (out.isNotEmpty) out.writeln();
    return out.toString();
  }

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final out = StringBuffer();
    final bytes = _inBytes(table);
    String? statistic;
    for (final row in suite.rows) {
      for (var c = 0; c < row.cells.length; c++) {
        final m = row.cells[c];
        if (m == null) continue;
        if (m.statistic.label != statistic) {
          statistic = m.statistic.label;
          out.writeln('statistic: $statistic');
        }
        final name =
            _goName([table.title, suite.name, row.name, table.columns[c]]);
        final perSample = m.samples > 0 ? (m.runs / m.samples).round() : 0;
        final runs = perSample < 1 ? 1 : perSample;
        final samples =
            m.sampleMicros.isEmpty ? [m.runtimeMicros] : m.sampleMicros;
        for (final micros in samples) {
          out.write('$name $runs ${_number(micros * 1000)} ns/op');
          if (bytes && m.size > 0 && micros > 0) {
            out.write(' ${_number(m.size / micros)} MB/s');
          }
          out.writeln();
        }
      }
    }
    return out.toString();
  }

  @override
  String footer(Comparison table) => '';
}

/// Renders a table as comma-separated values, one line per measured cell,
/// for a spreadsheet or a script: `--format=csv`, or an `--out` file that
/// ends in `.csv`.
///
/// The [header] is the line
/// `title,suite,row,column,ns_per_run,margin_pct,size,ratio,samples,runs,outliers`.
/// Values are in base units whatever the table shows: the time of one run
/// in nanoseconds, the 95% confidence margin as a percentage of it (empty
/// when unknown), and the score as a multiple of the baseline row's (empty
/// when there is none; see [ComparisonCell.ratio]). A field with a comma, a
/// quote or a line break is quoted, as RFC 4180 says, and lines end with a
/// line feed. A program with several tables writes the header before each.
///
/// {@category Reporting}
class CsvRenderer extends Renderer {
  /// Creates a renderer.
  const CsvRenderer();

  @override
  String header(Comparison table) => 'title,suite,row,column,ns_per_run,'
      'margin_pct,size,ratio,samples,runs,outliers\n';

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final out = StringBuffer();
    for (var r = 0; r < suite.rows.length; r++) {
      for (var c = 0; c < table.columns.length; c++) {
        final cell = table.cell(suite, r, c);
        final m = cell.measurement;
        if (m == null) continue;
        out.writeln([
          _csvField(table.title ?? ''),
          _csvField(suite.name),
          _csvField(suite.rows[r].name),
          _csvField(table.columns[c]),
          _number(m.runtimeMicros * 1000),
          if (m.marginMicros > 0) _number(m.relativeMargin * 100) else '',
          '${m.size}',
          switch (cell.ratio) { final ratio? => _number(ratio), _ => '' },
          '${m.samples}',
          '${m.runs}',
          '${m.outliers}',
        ].join(','));
      }
    }
    return out.toString();
  }

  @override
  String footer(Comparison table) => '';
}

/// Whether the cells of [table] are rates of bytes, so `MB/s` applies.
bool _inBytes(Comparison table) => table.metric.name == Metric.throughput.name;

/// [value] as text that reads the same on every runtime: without a
/// fraction when it is whole (the VM would write `2000.0`, JavaScript
/// `2000`).
String _number(double value) =>
    value.isFinite && value == value.truncateToDouble() && value.abs() < 1e15
        ? value.toStringAsFixed(0)
        : '$value';

/// [key] as the Go format wants a configuration key: lower case, with `-`
/// before each letter that was upper case, and `_` for whitespace.
String _configKey(String key) => key
    .replaceAllMapped(RegExp('[A-Z]'), (m) => '-${m[0]!.toLowerCase()}')
    .replaceAll(RegExp(r'\s+'), '_');

/// `Benchmark` and the non-empty [parts] joined by `/` (see
/// [GoBenchRenderer]).
String _goName(List<String?> parts) {
  final separators = RegExp(r'[\s/]+');
  var name = [
    for (final part in parts)
      if (part != null && part.trim().isNotEmpty)
        part.trim().replaceAll(separators, '_'),
  ].join('/');
  if (name.isNotEmpty) name = name[0].toUpperCase() + name.substring(1);
  if (RegExp(r'-[0-9]+$').hasMatch(name)) name += '_';
  return 'Benchmark$name';
}

/// [text] as a CSV field: in quotes, with its quotes doubled, when it has a
/// comma, a quote or a line break.
String _csvField(String text) => text.contains(RegExp('[,"\r\n]'))
    ? '"${text.replaceAll('"', '""')}"'
    : text;
