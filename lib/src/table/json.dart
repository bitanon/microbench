part of 'table.dart';

/// Parses tables written as JSON: one table per line (as
/// [JsonTableRenderer] and `--save` write them), a JSON array of tables, or
/// a single table.
///
/// Throws:
/// - [FormatException] if the text is not valid JSON.
List<Comparison> parseComparisons(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return [];
  if (trimmed.startsWith('[')) {
    return [
      for (final t in jsonDecode(trimmed) as List<Object?>)
        Comparison.fromJson(t! as Map<String, Object?>),
    ];
  }
  Object? object;
  try {
    object = jsonDecode(trimmed);
  } on FormatException {
    return [
      for (final line in const LineSplitter().convert(trimmed))
        if (line.trim().isNotEmpty)
          Comparison.fromJson(jsonDecode(line) as Map<String, Object?>),
    ];
  }
  return [Comparison.fromJson(object! as Map<String, Object?>)];
}
