// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';

import 'comparison.dart';
import 'diff.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'program_options.dart';
import 'renderer.dart';
import 'settings.dart';
import 'suite.dart';

/// The usage text of [runMain].
const runMainUsage = '''
Options:
$programOptionsUsage
  -h, --help          show this help

With no arguments, options come from the MICROBENCH_ARGS environment
variable: a JSON list, or options separated by spaces.
''';

/// The define that carries arguments into programs compiled for the web,
/// where `main` gets none: a JSON list of strings, set by
/// `dart run microbench --target=js,wasm`.
const _definedArgs = String.fromEnvironment('microbench.args');

/// [args]; when empty, the arguments in [defined] (a JSON list); when that
/// is empty too, those in [environment], by default the `MICROBENCH_ARGS`
/// environment variable (a JSON list, or options separated by spaces).
List<String> effectiveArgs(
  List<String> args, [
  String defined = _definedArgs,
  String? environment,
]) {
  if (args.isNotEmpty) return args;
  if (defined.isNotEmpty) return _jsonList(defined);
  final env = (environment ?? platform.environmentArgs() ?? '').trim();
  if (env.startsWith('[')) return _jsonList(env);
  return [
    for (final a in env.split(RegExp(r'\s+')))
      if (a.isNotEmpty) a
  ];
}

List<String> _jsonList(String json) =>
    [for (final a in jsonDecode(json) as List<Object?>) '$a'];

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

/// Runs a benchmark program's [body] with options from [args], the command
/// line given to `main`.
///
/// Every `compare`, `matrix`, `runComparison` and `benchmark` inside [body]
/// picks up the options (see [runMainUsage]) unless its own arguments say
/// otherwise. Settings not given by [args] come from any enclosing
/// [BenchmarkSettings.apply]. Benchmarks declared with `benchmark` run at the end.
///
/// ```dart
/// Future<void> main(List<String> args) => runMain(args, () async {
///   await compare('sum', {'loop': sumLoop, 'fold': sumFold});
/// });
/// ```
///
/// A `void main()` that calls `compare` or `runComparison` directly needs no
/// `runMain`: those read the `MICROBENCH_ARGS` environment variable through
/// [BenchmarkSettings.current] (see its documentation).
///
/// Writing files (`--out`, `--save`, `--baseline`) needs `dart:io`; on the
/// web, redirect the output instead. An invalid option prints the usage and
/// sets exit code 64; a regression against `--baseline` sets exit code 1.
Future<void> runMain(List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final effective = effectiveArgs(args);
  final values = programOptionValues(effective);
  if (values == null || values.containsKey('-h')) {
    console.write(values == null
        ? 'Invalid argument: ${_badArgument(effective)}\n\n$runMainUsage'
        : runMainUsage);
    if (values == null) platform.setExitCode(64);
    return;
  }

  final outer = BenchmarkSettings.current;
  final outPath = values['--out'];
  final format = values['--format'] ?? _formatOf(outPath);
  final fileRenderer = _renderers[format];
  final threshold = double.tryParse(values['--threshold'] ?? '5');
  if (fileRenderer == null || threshold == null) {
    console.write('Invalid --format or --threshold\n\n$runMainUsage');
    platform.setExitCode(64);
    return;
  }
  final parsed = parseSettings(effectiveArgs(args));

  final filter = values['--filter'];
  final sink = outPath == null
      ? outer.out ?? console
      : platform.openOutput(outPath, echo: true);
  final tables = <Comparison>[];
  final settings = BenchmarkSettings(
    options: parsed.options ?? outer.options,
    filter: filter == null ? outer.filter : parsed.filter,
    renderer: values.containsKey('--format') || outPath != null
        ? fileRenderer
        : parsed.renderer ?? outer.renderer ?? fileRenderer,
    out: sink,
    verify: parsed.verify || outer.verify,
    onComparison: (table) {
      tables.add(table);
      outer.onComparison?.call(table);
    },
  );
  try {
    await settings.apply(() async {
      await body();
      await runRegistered();
    });
    final save = values['--save'];
    if (save != null) {
      platform.writeText(
          save, [for (final t in tables) '${jsonEncode(t.toJson())}\n'].join());
    }
    final baseline = values['--baseline'];
    if (baseline != null) {
      final diff = BenchmarkDiff(
        parseComparisons(platform.readText(baseline)),
        tables,
        threshold: threshold / 100,
      );
      sink.write('\nCompared with $baseline:\n\n${diff.render()}');
      if (diff.regressions.isNotEmpty) platform.setExitCode(1);
    }
  } finally {
    if (outPath != null) platform.closeOutput(sink);
  }
}

String _formatOf(String? path) {
  final p = (path ?? '').toLowerCase();
  if (p.endsWith('.md')) return 'markdown';
  if (p.endsWith('.html') || p.endsWith('.htm')) return 'html';
  if (p.endsWith('.json') || p.endsWith('.jsonl')) return 'json';
  return 'text';
}
