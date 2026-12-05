part of 'renderer.dart';

/// Renders aligned plain text for a terminal. Each group is a small table
/// of its own, headed by the group name and the column headers.
class TextTableRenderer extends TableRenderer {
  /// Creates a renderer.
  const TextTableRenderer({this.separator = '  ', this.showWarnings = true});

  /// The text between columns.
  final String separator;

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
    if (cell.isBest) text += ' [best]';
    final ratio = cell.ratio;
    if (ratio != null) {
      text += cell.isSimilar ? ' (≈ same)' : ratioText(ratio, 1, ' (', ')');
    }
    return text;
  }

  @override
  String footer(Comparison table) =>
      _warnings(table, showWarnings, 'Warning: ');
}
