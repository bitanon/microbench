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

/// The renderer called [name]: a built-in, or one from [extra], which wins
/// over a built-in with the same name. `null` for an unknown name.
TableRenderer? _rendererNamed(
  String? name, [
  Map<String, TableRenderer> extra = const {},
]) {
  if (name == null) return null;
  return extra[name] ?? _renderers[name];
}

/// The timing, row filter, renderer and verify settings in [args], the
/// benchmark options of a command line (see [runMainUsage]).
///
/// Parameters:
/// - [args]: the command line.
/// - [values]: [args] already parsed by [programOptionValues], when the
///   caller has them, so the options are not parsed twice.
/// - [formats]: extra names for `--format`, tried before the built-in ones
///   (see [BenchmarkSettings.formats]).
///
/// Throws:
/// - [FormatException] if an option is not a benchmark option or the
///   `--format` renderer is unknown.
BenchmarkSettings parseSettings(
  List<String> args, {
  Map<String, String?>? values,
  Map<String, TableRenderer> formats = const {},
}) {
  values ??= programOptionValues(args);
  if (values == null || values.containsKey('-h')) {
    throw FormatException('not a benchmark option', args);
  }
  final format = values['--format'];
  final renderer = _rendererNamed(format, formats);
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
    formats: formats,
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

/// The format name of [path]: the extension when [formats] names it, else a
/// built-in one for the common extensions, else `text`.
String _formatOfPath(
  String? path, [
  Map<String, TableRenderer> formats = const {},
]) {
  final p = (path ?? '').toLowerCase();
  final dot = p.lastIndexOf('.');
  if (dot >= 0 && formats.containsKey(p.substring(dot + 1))) {
    return p.substring(dot + 1);
  }
  if (p.endsWith('.md')) return 'markdown';
  if (p.endsWith('.html') || p.endsWith('.htm')) return 'html';
  if (p.endsWith('.json') || p.endsWith('.jsonl')) return 'json';
  return 'text';
}
