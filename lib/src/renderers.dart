// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'comparison.dart';
import 'format.dart';
import 'measurement.dart';

/// Turns a [Comparison] into text, in three parts so a table can be written
/// while it is still being measured: [header], one [group] per group, then
/// [footer]. A report that `runMain` writes ends with [trailer].
abstract class TableRenderer {
  /// Creates a renderer.
  const TableRenderer();

  /// The text before the first group: the title and column headers.
  String header(Comparison table);

  /// The text for one measured [group] of [table].
  String group(Comparison table, ComparisonGroup group);

  /// The text after the last group.
  String footer(Comparison table);

  /// The text after the last table of a report that `runMain` writes,
  /// given [environment]: one line describing where the benchmarks ran,
  /// such as the processor (see `environmentSummary` in
  /// `package:microbench/io.dart`). Not written on the web, where nothing
  /// describes the machine. Nothing by default.
  String trailer(String environment) => '';

  /// The whole [table] at once.
  String render(Comparison table) {
    final out = StringBuffer(header(table));
    for (final g in table.groups) {
      out.write(group(table, g));
    }
    out.write(footer(table));
    return out.toString();
  }
}

String _warnings(Comparison table, bool show, String prefix) {
  if (!show) return '';
  final out = StringBuffer();
  for (final warning in table.warnings) {
    out.writeln('$prefix$warning');
  }
  if (out.isNotEmpty) out.writeln();
  return out.toString();
}

/// `> Measured on ...`: [environment] in a Markdown quote, or nothing when
/// not [show]n.
String _measuredOn(String environment, bool show) =>
    show ? '> Measured on $environment\n' : '';

String _heading(String? title, int level) {
  if (title == null || level <= 0) return '';
  return '${'#' * level} $title\n\n';
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _escapeMarkdown(String text) =>
    text.replaceAll('|', r'\|').replaceAll('\n', ' ');

/// ` ±0.4%`: [Measurement.relativeMargin] after a space, or empty when the
/// margin is unknown.
String _margin(Measurement m) =>
    m.marginMicros > 0 ? ' ±${formatDecimal(m.relativeMargin * 100, 1)}%' : '';

/// How a Markdown or HTML cell shows its ranking.
final class CellStyle {
  /// Creates a style. Pass `barWidth: 0` to hide the bars.
  const CellStyle({
    this.barWidth = 16,
    this.barFilled = '█',
    this.barEmpty = '░',
    this.bestMark = '🌟',
    this.fasterMark = '🔺',
    this.slowerMark = '🔻',
    this.similarMark = '〰️',
    this.ratios = true,
    this.margins = true,
  });

  /// The default style with emoji as HTML entities, for HTML output.
  static const html = CellStyle(
    bestMark: '&#127775;',
    fasterMark: '&#128314;',
    slowerMark: '&#128315;',
    similarMark: '&#12336;&#65039;',
  );

  /// Characters in a bar; 0 hides the bars.
  final int barWidth;

  /// The character for the filled part of a bar.
  final String barFilled;

  /// The character for the empty part of a bar.
  final String barEmpty;

  /// Marks the best cell of a column within its group, when the cell shows
  /// no ratio.
  final String bestMark;

  /// Precedes the ratio of a cell faster than the baseline.
  final String fasterMark;

  /// Precedes the ratio of a cell slower than the baseline.
  final String slowerMark;

  /// No longer shown: every cell shows its ratio to the baseline, and none
  /// when it is 1 to two decimals.
  @Deprecated('No longer shown; cells always show their ratio')
  final String similarMark;

  /// Whether non-baseline cells show their ratio to the baseline.
  final bool ratios;

  /// Whether cells show the 95% confidence margin of their time, such as
  /// `±0.4%` (see [Measurement.relativeMargin]).
  final bool margins;

  /// A bar of [barWidth] characters, filled in proportion to the cell's
  /// score against the best. A measured cell always fills at least one.
  String bar(ComparisonCell cell) {
    var filled = (cell.fraction * barWidth).round();
    if (filled < 1) filled = 1;
    if (filled > barWidth) filled = barWidth;
    return barFilled * filled + barEmpty * (barWidth - filled);
  }

  /// The ratio to the baseline after its mark, such as `🔻2.5x`, or empty
  /// when it is 1 to two decimals; otherwise [bestMark] for the best cell;
  /// otherwise empty. So with a baseline and [ratios], only the baseline
  /// cell can get [bestMark].
  String marks(ComparisonCell cell) {
    final ratio = cell.ratio;
    if (ratios && ratio != null && ratio > 0) {
      final faster = ratio >= 1;
      final text = formatDecimal(faster ? ratio : 1 / ratio);
      if (text == '1') return '';
      return '${faster ? fasterMark : slowerMark}${text}x';
    }
    return cell.isBest ? bestMark : '';
  }
}

/// Renders a GitHub-flavored Markdown table. The group name is shown on the
/// first row of each group.
class MarkdownTableRenderer extends TableRenderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// heading of that level above the table.
  const MarkdownTableRenderer({
    this.style = const CellStyle(),
    this.headingLevel = 3,
    this.showWarnings = true,
    this.showEnvironment = true,
  });

  /// How cells show their ranking.
  final CellStyle style;

  /// The heading level of the title; 0 omits it.
  final int headingLevel;

  /// Whether to list [Comparison.warnings] below the table.
  final bool showWarnings;

  /// Whether a report that `runMain` writes ends with the machine the
  /// benchmarks ran on (see [trailer]).
  final bool showEnvironment;

  @override
  String header(Comparison table) {
    final out = StringBuffer(_heading(table.title, headingLevel));
    final names = [table.groupHeader, table.rowHeader, ...table.columns];
    out.writeln('| ${names.map(_escapeMarkdown).join(' | ')} |');
    out.writeln('|${' --- |' * names.length}');
    return out.toString();
  }

  @override
  String group(Comparison table, ComparisonGroup group) {
    final out = StringBuffer();
    for (var r = 0; r < group.rows.length; r++) {
      final cells = [
        r == 0 ? _escapeMarkdown(group.name) : '',
        _escapeMarkdown(group.rows[r].name),
        for (var c = 0; c < table.columns.length; c++)
          _cell(table, table.cell(group, r, c)),
      ];
      out.writeln('| ${cells.join(' | ')} |');
    }
    return out.toString();
  }

  String _cell(Comparison table, ComparisonCell cell) {
    final m = cell.measurement;
    if (m == null) return '';
    var label = _escapeMarkdown(table.metric.format(m));
    if (cell.isBest) label = '**$label**';
    if (style.margins) label += _margin(m);
    final marks = style.marks(cell);
    if (marks.isNotEmpty) label = '$label $marks';
    if (style.barWidth <= 0) return label;
    return '`${style.bar(cell)}` <br> $label';
  }

  @override
  String footer(Comparison table) =>
      '\n${_warnings(table, showWarnings, '> **Warning:** ')}';

  /// `> Measured on ` and [environment], unless not [showEnvironment].
  @override
  String trailer(String environment) =>
      _measuredOn(environment, showEnvironment);
}

/// Renders an HTML `<table>`, with each group name spanning its rows. HTML
/// tables also render inside Markdown files such as a README.
class HtmlTableRenderer extends TableRenderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// Markdown heading of that level above the table.
  const HtmlTableRenderer({
    this.style = CellStyle.html,
    this.headingLevel = 3,
    this.showWarnings = true,
    this.showEnvironment = true,
  });

  /// How cells show their ranking.
  final CellStyle style;

  /// The Markdown heading level of the title; 0 omits it.
  final int headingLevel;

  /// Whether to list [Comparison.warnings] below the table.
  final bool showWarnings;

  /// Whether a report that `runMain` writes ends with the machine the
  /// benchmarks ran on (see [trailer]).
  final bool showEnvironment;

  @override
  String header(Comparison table) {
    final out = StringBuffer(_heading(table.title, headingLevel));
    out.writeln('<table>');
    out.writeln('<thead>');
    out.writeln('  <tr>');
    out.writeln('    <th>${_escapeHtml(table.groupHeader)}</th>');
    out.writeln('    <th>${_escapeHtml(table.rowHeader)}</th>');
    for (final column in table.columns) {
      out.writeln('    <th>${_escapeHtml(column)}</th>');
    }
    out.writeln('  </tr>');
    out.writeln('</thead>');
    out.writeln('<tbody>');
    return out.toString();
  }

  @override
  String group(Comparison table, ComparisonGroup group) {
    final out = StringBuffer();
    final rows = group.rows;
    for (var r = 0; r < rows.length; r++) {
      out.writeln('  <tr>');
      if (r == 0) {
        final span = rows.length > 1 ? ' rowspan="${rows.length}"' : '';
        out.writeln('    <td$span>${_escapeHtml(group.name)}</td>');
      }
      out.writeln('    <td>${_escapeHtml(rows[r].name)}</td>');
      for (var c = 0; c < table.columns.length; c++) {
        out.writeln('    <td>${_cell(table, table.cell(group, r, c))}</td>');
      }
      out.writeln('  </tr>');
    }
    return out.toString();
  }

  String _cell(Comparison table, ComparisonCell cell) {
    final m = cell.measurement;
    if (m == null) return '';
    var label = _escapeHtml(table.metric.format(m));
    if (cell.isBest) label = '<b>$label</b>';
    if (style.margins) label += _margin(m);
    final marks = style.marks(cell);
    if (marks.isNotEmpty) label = '$label $marks';
    if (style.barWidth <= 0) return '<small>$label</small>';
    return '<code>${style.bar(cell)}</code> <br> <small>$label</small>';
  }

  @override
  String footer(Comparison table) => '</tbody>\n</table>\n\n'
      '${_warnings(table, showWarnings, '> **Warning:** ')}';

  /// `> Measured on ` and [environment], unless not [showEnvironment].
  @override
  String trailer(String environment) =>
      _measuredOn(environment, showEnvironment);
}

/// Renders aligned plain text for a terminal. Each group is a small table
/// of its own, headed by the group name and the column headers.
class TextTableRenderer extends TableRenderer {
  /// Creates a renderer.
  const TextTableRenderer({
    this.separator = '  ',
    this.showWarnings = true,
    this.margins = true,
  });

  /// The text between columns.
  final String separator;

  /// Whether cells show the 95% confidence margin of their time, such as
  /// `±0.4%` (see [Measurement.relativeMargin]).
  final bool margins;

  /// Whether to list [Comparison.warnings] after the table.
  final bool showWarnings;

  @override
  String header(Comparison table) {
    final title = table.title;
    if (title == null) return '';
    return '$title\n${'=' * title.length}\n\n';
  }

  @override
  String group(Comparison table, ComparisonGroup group) {
    final lines = <List<String>>[
      [group.name, ...table.columns],
      for (var r = 0; r < group.rows.length; r++)
        [
          '  ${group.rows[r].name}',
          for (var c = 0; c < table.columns.length; c++)
            _cell(table, table.cell(group, r, c)),
        ],
    ];
    final widths = List<int>.filled(lines.first.length, 0);
    for (final line in lines) {
      for (var i = 0; i < line.length; i++) {
        if (line[i].length > widths[i]) widths[i] = line[i].length;
      }
    }
    final out = StringBuffer();
    for (final line in lines) {
      final padded = [
        for (var i = 0; i < line.length; i++) line[i].padRight(widths[i]),
      ];
      out.writeln(padded.join(separator).trimRight());
    }
    out.writeln();
    return out.toString();
  }

  String _cell(Comparison table, ComparisonCell cell) {
    final m = cell.measurement;
    if (m == null) return '-';
    var text = table.metric.format(m);
    if (margins) text += _margin(m);
    if (cell.isBest) text += ' [best]';
    final ratio = cell.ratio;
    if (ratio != null) text += ratioText(ratio, 1, ' (', ')');
    return text;
  }

  @override
  String footer(Comparison table) =>
      _warnings(table, showWarnings, 'Warning: ');
}

/// Renders each table as one line of JSON (see [Comparison.toJson]), so a
/// run with several tables writes JSON Lines that [parseComparisons] reads
/// back. Nothing is written until the table is complete.
class JsonTableRenderer extends TableRenderer {
  /// Creates a renderer.
  const JsonTableRenderer();

  @override
  String header(Comparison table) => '';

  @override
  String group(Comparison table, ComparisonGroup group) => '';

  @override
  String footer(Comparison table) => '${jsonEncode(table.toJson())}\n';
}
