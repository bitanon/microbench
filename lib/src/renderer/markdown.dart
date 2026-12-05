part of 'renderer.dart';

/// Renders a GitHub-flavored Markdown table. The group name is shown on the
/// first row of each group.
class MarkdownTableRenderer extends TableRenderer {
  /// Creates a renderer. A [headingLevel] above 0 writes the title as a
  /// heading of that level above the table.
  const MarkdownTableRenderer({
    this.style = const CellStyle(),
    this.headingLevel = 3,
    this.showWarnings = true,
  });

  /// How cells show their ranking.
  final CellStyle style;

  /// The heading level of the title; 0 omits it.
  final int headingLevel;

  /// Whether to list [Comparison.warnings] below the table.
  final bool showWarnings;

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
    final marks = style.marks(cell);
    if (marks.isNotEmpty) label = '$label $marks';
    if (style.barWidth <= 0) return label;
    return '`${style.bar(cell)}` <br> $label';
  }

  @override
  String footer(Comparison table) =>
      '\n${_warnings(table, showWarnings, '> **Warning:** ')}';
}
