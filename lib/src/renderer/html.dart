part of 'renderer.dart';

/// Renders an HTML `<table>`, with each group name spanning its rows. HTML
/// tables also render inside Markdown files such as a README.
class HtmlTableRenderer extends TableRenderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// Markdown heading of that level above the table.
  const HtmlTableRenderer({
    this.style = CellStyle.html,
    this.headingLevel = 3,
    this.showWarnings = true,
  });

  /// How cells show their ranking.
  final CellStyle style;

  /// The Markdown heading level of the title; 0 omits it.
  final int headingLevel;

  /// Whether to list [Comparison.warnings] below the table.
  final bool showWarnings;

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
    final marks = style.marks(cell);
    if (marks.isNotEmpty) label = '$label $marks';
    if (style.barWidth <= 0) return '<small>$label</small>';
    return '<code>${style.bar(cell)}</code> <br> <small>$label</small>';
  }

  @override
  String footer(Comparison table) => '</tbody>\n</table>\n\n'
      '${_warnings(table, showWarnings, '> **Warning:** ')}';
}
