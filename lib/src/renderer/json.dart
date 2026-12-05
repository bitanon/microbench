part of 'renderer.dart';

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
