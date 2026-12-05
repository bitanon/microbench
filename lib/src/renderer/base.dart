part of 'renderer.dart';

/// Turns a [Comparison] into text, in three parts so a table can be written
/// while it is still being measured: [header], one [group] per group, then
/// [footer].
abstract class TableRenderer {
  /// Creates a renderer.
  const TableRenderer();

  /// The text before the first group: the title and column headers.
  String header(Comparison table);

  /// The text for one measured [group] of [table].
  String group(Comparison table, ComparisonGroup group);

  /// The text after the last group.
  String footer(Comparison table);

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
