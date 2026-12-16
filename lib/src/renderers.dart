// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:math' as math;

import 'comparison.dart';
import 'format.dart';
import 'measurement.dart';

/// Turns a [Comparison] into text, in three parts so a table can be written
/// while it is still being measured: [header], one [suite] per suite, then
/// [footer]. A report that `microbench` writes ends with [trailer].
///
/// {@category Reporting}
abstract class Renderer {
  /// Creates a renderer.
  const Renderer();

  /// The text before the first suite: the title and column headers.
  String header(Comparison table);

  /// The text for one measured [suite] of [table].
  String suite(Comparison table, ComparisonSuite suite);

  /// The text after the last suite.
  String footer(Comparison table);

  /// The text after the last table of a report that `microbench` writes,
  /// given [environment]: one line describing where the benchmarks ran,
  /// such as the operating system (see `describeEnvironment` in
  /// `package:microbench/io.dart`). Not written on the web, where nothing
  /// describes the machine. Nothing by default.
  String trailer(String environment) => '';

  /// The text after the last table of a report that `microbench` writes,
  /// before the [trailer], for [notes] about where the tables were measured
  /// (see [Comparison.notes] and [notesOf]); nothing when there are none.
  /// Nothing by default.
  String notes(List<String> notes) => '';

  /// The whole [table] at once.
  String render(Comparison table) {
    final out = StringBuffer(header(table));
    for (final g in table.suites) {
      out.write(suite(table, g));
    }
    out.write(footer(table));
    return out.toString();
  }
}

String _warnings(Comparison table, bool show, String prefix) =>
    show ? _lines(table.warnings, prefix) : '';

/// [Comparison.geomeans] in one line after [prefix], then a blank line:
/// `crypto 1.75x slower (14 cells) · pc 3.2x slower (14 cells)`; nothing
/// when there are none or not [show]n. For Markdown and HTML.
String _geomeans(Comparison table, bool show, String prefix) {
  if (!show) return '';
  final geomeans = table.geomeans;
  if (geomeans.isEmpty) return '';
  final parts = [
    for (final (:row, :ratio, :cells) in geomeans)
      '$row ${formatRatio(ratio, 1)} ($cells cells)',
  ];
  return '$prefix${parts.join(' · ')}\n\n';
}

/// How many times slower [cell] is than the best cell of its column: the
/// best score over its own, above 1. `null` for a skipped cell, for the
/// best itself, and when there is no finite ratio: a score of 0, or a best
/// that is infinite (a time of 0).
double? _slowdown(ComparisonCell cell) {
  if (cell.isSkipped || cell.isBest) return null;
  final best = cell.best;
  return cell.score > 0 && best.isFinite ? best / cell.score : null;
}

/// The overall standing of the rows of [table] in two or more suites, in
/// the order they first appear; none unless there are two such rows.
///
/// Each row's score is the geometric mean of its [_slowdown]s over its
/// cells, counting each best cell as 1 and leaving out a cell with no
/// finite slowdown. The row with the lowest score is the winner, with a
/// slowdown of exactly 1; every other row gets its score over the
/// winner's.
List<({String row, double slowdown})> _overallSlowdowns(Comparison table) {
  final logs = <String, double>{};
  final cells = <String, int>{};
  final suiteCounts = <String, int>{};
  for (final suite in table.suites) {
    final seen = <String>{};
    for (var r = 0; r < suite.rows.length; r++) {
      final name = suite.rows[r].name;
      for (var c = 0; c < table.columns.length; c++) {
        final cell = table.cell(suite, r, c);
        final slowdown = cell.isBest ? 1.0 : _slowdown(cell);
        if (slowdown == null) continue;
        logs[name] = (logs[name] ?? 0) + math.log(slowdown);
        cells[name] = (cells[name] ?? 0) + 1;
        if (seen.add(name)) {
          suiteCounts[name] = (suiteCounts[name] ?? 0) + 1;
        }
      }
    }
  }
  final means = {
    for (final MapEntry(key: row, value: sum) in logs.entries)
      if (suiteCounts[row]! >= 2) row: sum / cells[row]!,
  };
  if (means.length < 2) return const [];
  final winner = means.values.reduce(math.min);
  return [
    for (final MapEntry(key: row, value: mean) in means.entries)
      (row: row, slowdown: mean == winner ? 1.0 : math.exp(mean - winner)),
  ];
}

/// Each of [lines] after [prefix], then a blank line; nothing for none.
String _lines(List<String> lines, String prefix) =>
    lines.isEmpty ? '' : '${[for (final l in lines) '$prefix$l\n'].join()}\n';

/// The notes of [tables] (see [Comparison.notes]), each once, in order.
List<String> notesOf(List<Comparison> tables) =>
    {for (final t in tables) ...t.notes}.toList();

/// Where [tables] were measured, for [Renderer.trailer]: the `summary` that
/// the last table saved; for a table saved before 0.10.0, which has none, a
/// shorter line from its `cpus`, `os`, `dart` and `runtime`; `null` when
/// the last table names none of them, as on the web. Then the most memory
/// a program held, the largest `peakRss` the tables saved: each program
/// saves it with its last table.
String? measuredOn(List<Comparison> tables) {
  if (tables.isEmpty) return null;
  final e = tables.last.environment;
  final line = e['summary'] ?? _savedLine(e);
  if (line == null) return null;
  final peaks = [
    for (final t in tables)
      if (int.tryParse(t.environment['peakRss'] ?? '') case final peak?) peak,
  ];
  if (peaks.isEmpty) return line;
  return '$line; peak memory '
      '${formatSize(peaks.reduce((a, b) => a > b ? a : b))}';
}

/// The line of [measuredOn] from the keys of [e] that 0.9 saved.
String? _savedLine(Map<String, String> e) {
  final runtime = e['runtime'];
  final parts = [
    if (e['cpus'] case final cpus?) '$cpus logical processors',
    if (e['os'] case final os?) os,
    if (e['dart'] case final dart?)
      runtime == null ? 'Dart $dart' : 'Dart $dart, ${runtime.toUpperCase()}',
  ];
  return parts.isEmpty ? null : parts.join('; ');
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
///
/// {@category Reporting}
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

  /// Marks the best cell of a column within its suite, when the cell shows
  /// no ratio.
  final String bestMark;

  /// Precedes the ratio of a cell faster than the baseline.
  final String fasterMark;

  /// Precedes the ratio of a cell slower than the baseline.
  final String slowerMark;

  /// No longer shown: every cell shows its ratio to the baseline.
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

  /// The ratio to the baseline after its mark, such as `🔻2.5x`, even `🔻1x`
  /// when it is 1 to two decimals; otherwise [bestMark] for the best cell;
  /// otherwise empty. So with a baseline and [ratios], only the baseline
  /// cell can get [bestMark].
  String marks(ComparisonCell cell) {
    final ratio = cell.ratio;
    if (ratios && ratio != null && ratio > 0) {
      final faster = ratio >= 1;
      final text = formatDecimal(faster ? ratio : 1 / ratio);
      return '${faster ? fasterMark : slowerMark}${text}x';
    }
    return cell.isBest ? bestMark : '';
  }
}

/// Renders a GitHub-flavored Markdown table. The suite name is shown on the
/// first row of each suite.
///
/// {@category Reporting}
class MarkdownRenderer extends Renderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// heading of that level above the table.
  const MarkdownRenderer({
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

  /// Whether a report that `microbench` writes ends with its notes (see
  /// [notes]) and the machine the benchmarks ran on (see [trailer]).
  final bool showEnvironment;

  @override
  String header(Comparison table) {
    final out = StringBuffer(_heading(table.title, headingLevel));
    final names = [table.suiteHeader, table.rowHeader, ...table.columns];
    out.writeln('| ${names.map(_escapeMarkdown).join(' | ')} |');
    out.writeln('|${' --- |' * names.length}');
    return out.toString();
  }

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final out = StringBuffer();
    for (var r = 0; r < suite.rows.length; r++) {
      final cells = [
        r == 0 ? _escapeMarkdown(suite.name) : '',
        _escapeMarkdown(suite.rows[r].name),
        for (var c = 0; c < table.columns.length; c++)
          _cell(table, table.cell(suite, r, c)),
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

  /// A blank line, then the geomeans (see [Comparison.geomeans]) when the
  /// [style] shows ratios, then the warnings when [showWarnings].
  @override
  String footer(Comparison table) => '\n'
      '${_geomeans(table, style.ratios, '> **Geomean vs baseline:** ')}'
      '${_warnings(table, showWarnings, '> **Warning:** ')}';

  /// Each note as `> **Note:** `, unless not [showEnvironment].
  @override
  String notes(List<String> notes) =>
      showEnvironment ? _lines(notes, '> **Note:** ') : '';

  /// `> Measured on ` and [environment], unless not [showEnvironment].
  @override
  String trailer(String environment) =>
      _measuredOn(environment, showEnvironment);
}

/// Renders an HTML `<table>`, with each suite name spanning its rows. HTML
/// tables also render inside Markdown files such as a README.
///
/// {@category Reporting}
class HtmlRenderer extends Renderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// Markdown heading of that level above the table.
  const HtmlRenderer({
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

  /// Whether a report that `microbench` writes ends with its notes (see
  /// [notes]) and the machine the benchmarks ran on (see [trailer]).
  final bool showEnvironment;

  @override
  String header(Comparison table) {
    final out = StringBuffer(_heading(table.title, headingLevel));
    out.writeln('<table>');
    out.writeln('<thead>');
    out.writeln('  <tr>');
    out.writeln('    <th>${_escapeHtml(table.suiteHeader)}</th>');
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
  String suite(Comparison table, ComparisonSuite suite) {
    final out = StringBuffer();
    final rows = suite.rows;
    for (var r = 0; r < rows.length; r++) {
      out.writeln('  <tr>');
      if (r == 0) {
        final span = rows.length > 1 ? ' rowspan="${rows.length}"' : '';
        out.writeln('    <td$span>${_escapeHtml(suite.name)}</td>');
      }
      out.writeln('    <td>${_escapeHtml(rows[r].name)}</td>');
      for (var c = 0; c < table.columns.length; c++) {
        out.writeln('    <td>${_cell(table, table.cell(suite, r, c))}</td>');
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

  /// The end of the table, then the geomeans (see [Comparison.geomeans])
  /// when the [style] shows ratios, then the warnings when [showWarnings].
  @override
  String footer(Comparison table) => '</tbody>\n</table>\n\n'
      '${_geomeans(table, style.ratios, '> **Geomean vs baseline:** ')}'
      '${_warnings(table, showWarnings, '> **Warning:** ')}';

  /// Each note as `> **Note:** `, unless not [showEnvironment].
  @override
  String notes(List<String> notes) =>
      showEnvironment ? _lines(notes, '> **Note:** ') : '';

  /// `> Measured on ` and [environment], unless not [showEnvironment].
  @override
  String trailer(String environment) =>
      _measuredOn(environment, showEnvironment);
}

/// Renders aligned plain text for a terminal. Each suite is a small table
/// of its own, headed by the suite name and the column headers. The best
/// cell of each column is marked `[best]`, and each other cell shows how
/// many times slower it is than that one: `500 MB/s (2x slower)`.
///
/// {@category Reporting}
class TextRenderer extends Renderer {
  /// Creates a renderer.
  const TextRenderer({
    this.separator = '  ',
    this.showWarnings = true,
    this.margins = true,
  });

  /// The text between columns.
  final String separator;

  /// Whether cells show the 95% confidence margin of their time, such as
  /// `±0.4%` (see [Measurement.relativeMargin]).
  final bool margins;

  /// Whether to list [Comparison.warnings] after the table, and a
  /// report's notes (see [notes]) at its end.
  final bool showWarnings;

  @override
  String header(Comparison table) {
    final title = table.title;
    if (title == null) return '';
    return '$title\n${'=' * title.length}\n\n';
  }

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final lines = <List<String>>[
      [suite.name, ...table.columns],
      for (var r = 0; r < suite.rows.length; r++)
        [
          '  ${suite.rows[r].name}',
          for (var c = 0; c < table.columns.length; c++)
            _cell(table, table.cell(suite, r, c)),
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
    if (cell.isBest) return '$text [best]';
    final slowdown = _slowdown(cell);
    if (slowdown != null) text += ' (${formatDecimal(slowdown)}x slower)';
    return text;
  }

  /// When two or more rows are in two or more suites, the overall winner
  /// among them as `[best]`: the row whose cells are, on geometric mean,
  /// the fewest times slower than the best of their columns. Each other
  /// row shows how many times its geometric mean is the winner's, as
  /// `Geomean: pc [best] · crypto 1.75x slower`. Then the warnings when
  /// [showWarnings].
  @override
  String footer(Comparison table) {
    final geomeans = _overallSlowdowns(table);
    final line = geomeans.isEmpty
        ? ''
        : 'Geomean: ${[
            for (final (:row, :slowdown) in geomeans)
              slowdown == 1
                  ? '$row [best]'
                  : '$row ${formatDecimal(slowdown)}x slower',
          ].join(' · ')}\n\n';
    return line + _warnings(table, showWarnings, 'Warning: ');
  }

  /// Each note as `Note: `, unless not [showWarnings].
  @override
  String notes(List<String> notes) =>
      showWarnings ? _lines(notes, 'Note: ') : '';
}

/// Renders each suite as a table drawn with box characters, for a terminal.
/// The best cell of each column has a star, and each other cell shows how
/// many times slower it is than that one: `500 MB/s  ↓2×`. With [color],
/// ANSI escapes show the suite name and the column headers in bold, each
/// number in bold with its unit grey, the margins grey (yellow above 2%),
/// the star green and the slowdowns red.
///
/// `microbench` writes its tables with this renderer when they go to a
/// terminal that shows ANSI escapes and no option picks another format: as
/// wide as the terminal, and without colors when the `NO_COLOR`
/// environment variable is set.
///
/// {@category Reporting}
class RichRenderer extends Renderer {
  /// Creates a renderer.
  const RichRenderer({
    this.color = true,
    this.width,
    this.margins = true,
    this.showWarnings = true,
  });

  /// Whether to color the text with ANSI escapes.
  final bool color;

  /// The width of the terminal in characters, or `null` for no limit. A
  /// suite whose table would not fit is written in plain text instead, as
  /// [TextRenderer] writes it.
  final int? width;

  /// Whether cells show the 95% confidence margin of their time, such as
  /// `±0.4%` (see [Measurement.relativeMargin]).
  final bool margins;

  /// Whether to list [Comparison.warnings] after the table, and a
  /// report's notes (see [notes]) at its end.
  final bool showWarnings;

  String _paint(String code, String text) =>
      color && text.isNotEmpty ? '\x1b[${code}m$text\x1b[0m' : text;

  String _grey(String text) => _paint('90', text);

  /// [text] and spaces after it to fill [width] characters on screen.
  static String _pad(String text, String painted, int width) =>
      '$painted${' ' * (width - _length(text))}';

  /// The characters [text] takes on screen.
  static int _length(String text) => text.runes.length;

  /// The title in bold, on a line of its own; nothing without one.
  @override
  String header(Comparison table) {
    final title = table.title;
    return title == null ? '' : '${_paint('1', title)}\n';
  }

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final count = table.columns.length;
    final rows = [
      for (var r = 0; r < suite.rows.length; r++)
        [
          for (var c = 0; c < count; c++) _parts(table, table.cell(suite, r, c))
        ],
    ];
    // Within a column: numbers right-aligned, margins after them, ratios
    // right-aligned at its end.
    final layouts = [
      for (var c = 0; c < count; c++) _Layout(table.columns[c], rows, c),
    ];
    var nameWidth = _length(suite.name);
    for (final row in suite.rows) {
      nameWidth = math.max(nameWidth, _length(row.name));
    }
    final widths = [nameWidth, for (final l in layouts) l.width];
    // Each column takes its width, a space on either side and a border.
    final total = widths.fold(1, (sum, w) => sum + w + 3);
    if (width case final limit? when total >= limit) {
      return TextRenderer(margins: margins, showWarnings: showWarnings)
          .suite(table, suite);
    }
    final segments = [for (final w in widths) '─' * (w + 2)];
    String rule(String left, String middle, String right) =>
        _grey('$left${segments.join(middle)}$right');
    final bar = _grey('│');
    String line(List<String> cells) => '$bar ${cells.join(' $bar ')} $bar';
    final out = StringBuffer()
      ..writeln(rule('╭', '┬', '╮'))
      ..writeln(line([
        _pad(suite.name, _paint('1', suite.name), nameWidth),
        for (final l in layouts) _pad(l.header, _paint('1', l.header), l.width),
      ]))
      ..writeln(rule('├', '┼', '┤'));
    for (var r = 0; r < rows.length; r++) {
      final name = suite.rows[r].name;
      out.writeln(line([
        _pad(name, name, nameWidth),
        for (var c = 0; c < count; c++) _cell(rows[r][c], layouts[c]),
      ]));
    }
    // The next suite's box follows with no blank line; the footer starts
    // with one.
    out.writeln(rule('╰', '┴', '╯'));
    return out.toString();
  }

  /// The parts of [cell], in plain text, for [_Layout] and [_cell].
  _Parts _parts(Comparison table, ComparisonCell cell) {
    final m = cell.measurement;
    if (m == null) {
      return const (
        value: '-',
        margin: '',
        wide: false,
        best: false,
        slowdown: null
      );
    }
    return (
      value: table.metric.format(m),
      margin: margins ? _margin(m).trimLeft() : '',
      wide: m.relativeMargin > 0.02,
      best: cell.isBest,
      slowdown: _slowdown(cell),
    );
  }

  /// [parts] laid out in a column of [layout], painted.
  String _cell(_Parts parts, _Layout layout) {
    final (:value, :margin, :wide, :best, :slowdown) = parts;
    // The number in bold and its unit grey; a skipped cell's dash grey.
    final space = value.indexOf(' ');
    final painted = value == '-'
        ? _grey(value)
        : space < 0
            ? _paint('1', value)
            : '${_paint('1', value.substring(0, space))}'
                '${_grey(value.substring(space))}';
    final text = StringBuffer()
      ..write(' ' * (layout.value - _length(value)))
      ..write(painted);
    if (layout.margin > 0) {
      text
        ..write(' ')
        ..write(
            _pad(margin, _paint(wide ? '33' : '90', margin), layout.margin));
    }
    if (layout.rank > 0) {
      final plain = _rank(best, slowdown);
      text
        ..write('  ')
        ..write(' ' * (layout.rank - _length(plain)))
        ..write(_paintRank(plain, best));
    }
    return '$text${' ' * (layout.width - layout.plainWidth())}';
  }

  /// [rank], the end of a cell (see [_rank]): a green star when [best],
  /// else a slowdown in red.
  String _paintRank(String rank, bool best) =>
      _paint(best ? '1;32' : '31', rank);

  /// A blank line after the last suite. When two or more rows are in two
  /// or more suites, a star on the overall winner among them: the row
  /// whose cells are, on geometric mean, the fewest times slower than the
  /// best of their columns. Each other row shows how many times its
  /// geometric mean is the winner's, as `Geomean: pc ★ · crypto ↓1.75×`.
  /// Then the warnings when [showWarnings].
  @override
  String footer(Comparison table) {
    final out = StringBuffer('\n');
    final geomeans = _overallSlowdowns(table);
    if (geomeans.isNotEmpty) {
      out
        ..write(_grey('Geomean: '))
        ..write([
          for (final (:row, :slowdown) in geomeans)
            '$row ${_paintRank(_rank(slowdown == 1, slowdown), slowdown == 1)}',
        ].join(_grey(' · ')))
        ..write('\n\n');
    }
    if (showWarnings && table.warnings.isNotEmpty) {
      for (final w in table.warnings) {
        out.write('${_paint('33', 'Warning:')} $w\n');
      }
      out.write('\n');
    }
    return out.toString();
  }

  /// Each note after a grey `Note:`, unless not [showWarnings].
  @override
  String notes(List<String> notes) => showWarnings && notes.isNotEmpty
      ? '${[for (final n in notes) '${_grey('Note:')} $n\n'].join()}\n'
      : '';
}

/// The parts of a cell of a [RichRenderer] table, in plain text: its value,
/// its margin and whether that is wide (above 2%), whether it is the best
/// of its column, and how many times slower than the best it is.
typedef _Parts = ({
  String value,
  String margin,
  bool wide,
  bool best,
  double? slowdown,
});

/// The end of a cell in plain text: a star when [best], else [slowdown]
/// after a down arrow, as `↓2.5×`, even `↓1×` when it rounds to 1, or
/// nothing without one.
String _rank(bool best, double? slowdown) => best
    ? '★'
    : slowdown == null
        ? ''
        : '↓${formatDecimal(slowdown)}×';

/// How the cells of one column of a [RichRenderer] table line up: the
/// widths of their [value], [margin] and [rank] parts, and of the column.
final class _Layout {
  _Layout(this.header, List<List<_Parts>> rows, int column) {
    for (final row in rows) {
      final p = row[column];
      value = math.max(value, RichRenderer._length(p.value));
      margin = math.max(margin, RichRenderer._length(p.margin));
      rank = math.max(rank, RichRenderer._length(_rank(p.best, p.slowdown)));
    }
    width = math.max(RichRenderer._length(header), plainWidth());
  }

  /// The column header.
  final String header;

  /// The width of the widest part of its kind.
  var value = 0, margin = 0, rank = 0;

  /// The width of the column.
  late final int width;

  /// The width of a cell's parts laid out: a space before the margin, two
  /// before the rank.
  int plainWidth() =>
      value + (margin > 0 ? 1 + margin : 0) + (rank > 0 ? 2 + rank : 0);
}

/// Renders each table as one line of JSON (see [Comparison.toJson]), so a
/// run with several tables writes JSON Lines that [Comparison.parseAll] reads
/// back. Nothing is written until the table is complete.
///
/// {@category Reporting}
class JsonRenderer extends Renderer {
  /// Creates a renderer.
  const JsonRenderer();

  @override
  String header(Comparison table) => '';

  @override
  String suite(Comparison table, ComparisonSuite suite) => '';

  @override
  String footer(Comparison table) => '${jsonEncode(table.toJson())}\n';
}
