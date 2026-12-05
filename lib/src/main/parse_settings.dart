part of 'main.dart';

/// The `--name=value` options among [args], or `null` if an argument is not
/// a benchmark option. Help is reported under the name `-h`.
Map<String, String?>? programOptionValues(List<String> args) {
  final values = <String, String?>{};
  for (final arg in args) {
    if (arg == '-h' || arg == '--help') return const {'-h': null};
    if (!isProgramOption(arg)) return null;
    final eq = arg.indexOf('=');
    final key = eq < 0 ? arg : arg.substring(0, eq);
    values[key] = eq < 0 ? null : arg.substring(eq + 1);
  }
  return values;
}

/// The first of [args] that is not a benchmark option, for the error message.
///
/// A help flag returns before this is called, so one is always there.
String _badArgument(List<String> args) =>
    args.firstWhere((arg) => !isProgramOption(arg));

/// The renderers named by `--format`.
const _renderers = <String, TableRenderer>{
  'text': TextTableRenderer(),
  'markdown': MarkdownTableRenderer(),
  'md': MarkdownTableRenderer(),
  'html': HtmlTableRenderer(),
  'json': JsonTableRenderer(),
};

/// The timing, row filter, renderer and verify settings in [args], the
/// benchmark options of a command line (see [runMainUsage]).
///
/// Throws:
/// - [FormatException] if an option is not a benchmark option or the
///   `--format` renderer is unknown.
BenchmarkSettings parseSettings(List<String> args) {
  final values = programOptionValues(args);
  if (values == null || values.containsKey('-h')) {
    throw FormatException('not a benchmark option', args);
  }
  final format = values['--format'];
  final renderer = format == null ? null : _renderers[format];
  if (format != null && renderer == null) {
    throw FormatException('unknown --format', format);
  }
  final filter = values['--filter'];
  return BenchmarkSettings(
    options: values.containsKey('--thorough')
        ? BenchmarkOptions.thorough
        : values.containsKey('--quick')
            ? BenchmarkOptions.quick
            : null,
    filter: filter == null ? null : RegExp(filter),
    renderer: renderer,
    verify: values.containsKey('--verify'),
  );
}

/// The settings from the benchmark options that started the program, such as
/// `--quick`, kept from the `MICROBENCH_ARGS` environment variable that the
/// `microbench` runner sets. Empty when the program has none or its options
/// are malformed (the runner rejects malformed ones itself, so this is not a
/// failure: the program was started some other way).
BenchmarkSettings get environmentSettings {
  final args = effectiveArgs(const []);
  if (programOptionValues(args) == null) return const BenchmarkSettings();
  return settingsFromArgs(args);
}

/// [parseSettings] for [args] that may come from outside the program, or the
/// defaults when they are malformed (the runner rejects the same options, so
/// the program was started some other way).
BenchmarkSettings settingsFromArgs(List<String> args) {
  try {
    return parseSettings(args);
  } on FormatException catch (_) {
    return const BenchmarkSettings();
  }
}

String _formatOf(String? path) {
  final p = (path ?? '').toLowerCase();
  if (p.endsWith('.md')) return 'markdown';
  if (p.endsWith('.html') || p.endsWith('.htm')) return 'html';
  if (p.endsWith('.json') || p.endsWith('.jsonl')) return 'json';
  return 'text';
}
