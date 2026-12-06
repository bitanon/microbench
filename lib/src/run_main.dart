// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';

import 'comparison.dart';
import 'diff.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderers.dart';
import 'settings.dart';
import 'statistic.dart';
import 'suite.dart';

/// The options every benchmark program accepts, for the usage texts.
const programOptionsUsage = '''
  --quick             short runs, for trying things out
  --thorough          long runs, for close calls and published numbers
  --statistic=NAME    how samples become the reported time: trimmed-mean
                      (default), p10, median, fenced-mean, iq-mean,
                      hodges-lehmann or mean
  --filter=REGEX      only rows whose "title / group / row" matches
  --format=FORMAT     text, markdown, html, json, or a name registered in
                      BenchmarkSettings.formats (default: from --out, else text)
  --out=FILE          also write the tables to FILE
  --save=FILE         save every result as JSON lines, for --baseline or diff
  --baseline=FILE     compare with saved results; exit code 1 on a regression
  --threshold=PCT     smallest change --baseline reports (default: 5)
  --verify            fail if the rows of a group return different results''';

const _usage = '''
Options:
$programOptionsUsage
  -h, --help          show this help

With no arguments, options come from the MICROBENCH_ARGS environment
variable: a JSON list, or options separated by spaces.
''';

const _flags = ['--quick', '--thorough', '--verify'];
const _valued = [
  '--filter',
  '--format',
  '--out',
  '--save',
  '--baseline',
  '--threshold',
  '--statistic',
];

/// Whether [argument] is one of [programOptionsUsage], in its accepted form:
/// a flag alone, or a valued option with `=`.
bool isProgramOption(String argument) {
  final eq = argument.indexOf('=');
  return eq < 0
      ? _flags.contains(argument)
      : _valued.contains(argument.substring(0, eq));
}

/// The define that carries arguments into programs compiled for the web,
/// where `main` gets none: a JSON list, set by `--target=js,wasm`.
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

List<String> _jsonList(String json) => switch (jsonDecode(json)) {
      List<Object?> list => [for (final a in list) '$a'],
      _ => throw FormatException('Expected a JSON list', json),
    };

/// The program options in [args] by name, with `null` for a flag, and
/// whether help was asked for; `null` if an argument is not an option.
({Map<String, String?> values, bool help})? _parse(List<String> args) {
  final values = <String, String?>{};
  for (final arg in args) {
    if (arg == '--') break; // the program's own arguments follow
    if (arg == '-h' || arg == '--help') return (values: values, help: true);
    if (!isProgramOption(arg)) return null;
    final eq = arg.indexOf('=');
    values[eq < 0 ? arg : arg.substring(0, eq)] =
        eq < 0 ? null : arg.substring(eq + 1);
  }
  return (values: values, help: false);
}

const _renderers = <String, TableRenderer>{
  'text': TextTableRenderer(),
  'markdown': MarkdownTableRenderer(),
  'md': MarkdownTableRenderer(),
  'html': HtmlTableRenderer(),
  'json': JsonTableRenderer(),
};

/// The format name of [path]: its extension when [formats] names it, else a
/// built-in one for the common extensions, else `text`.
String _formatOfPath(String path, Map<String, TableRenderer> formats) {
  final dot = path.lastIndexOf('.');
  final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return switch (extension) {
    '' => 'text',
    _ when formats.containsKey(extension) => extension,
    'md' => 'markdown',
    'html' || 'htm' => 'html',
    'json' || 'jsonl' => 'json',
    _ => 'text',
  };
}

/// The settings that [values] ask for. The renderer is the one `--format`
/// names, or, with `--out` only, the one the file's extension names.
/// `--statistic` applies to the preset that `--quick` or `--thorough` names,
/// else to [base], else to the standard options.
///
/// Throws:
/// - [FormatException] if `--format`, `--filter`, `--threshold` or
///   `--statistic` is invalid.
BenchmarkSettings _settings(
  Map<String, String?> values,
  Map<String, TableRenderer> formats, {
  BenchmarkOptions? base,
}) {
  final out = values['--out'];
  final format =
      values['--format'] ?? (out == null ? null : _formatOfPath(out, formats));
  final renderer =
      format == null ? null : formats[format] ?? _renderers[format];
  if (format != null && renderer == null) {
    throw FormatException('unknown --format', format);
  }
  if (double.tryParse(values['--threshold'] ?? '5') == null) {
    throw FormatException('invalid --threshold', values['--threshold']);
  }
  final preset = values.containsKey('--thorough')
      ? BenchmarkOptions.thorough
      : values.containsKey('--quick')
          ? BenchmarkOptions.quick
          : null;
  final label = values['--statistic'];
  final statistic = label == null ? null : Statistic.byLabel(label);
  if (label != null && statistic == null) {
    throw FormatException('unknown --statistic', label);
  }
  return BenchmarkSettings(
    options: statistic == null
        ? preset
        : (preset ?? base ?? BenchmarkOptions.standard)
            .copyWith(statistic: statistic),
    filter: switch (values['--filter']) { final f? => RegExp(f), _ => null },
    renderer: renderer,
    formats: formats,
    verify: values.containsKey('--verify'),
  );
}

/// The settings of [args], by default the options the program was started
/// with (see [effectiveArgs]); the defaults when there are none, or when
/// they are malformed (the runner rejects malformed options itself, so the
/// program was started some other way).
BenchmarkSettings environmentSettings([List<String>? args]) {
  if (_parse(args ?? effectiveArgs(const []))
      case (values: final values, help: false)) {
    try {
      return _settings(values, const {});
    } on FormatException {
      // Malformed: fall through to the defaults.
    }
  }
  return const BenchmarkSettings();
}

/// Runs a benchmark program's [body] with the options in [args], the
/// command line given to `main`, and then the `benchmark`s it declared.
///
/// ```dart
/// void main(List<String> args) => runMain(args, () {
///   group('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// });
/// ```
///
/// Every `compare`, `matrix`, `runComparison` and `benchmark` inside [body]
/// picks up the options unless its own arguments say otherwise:
/// `--quick`, `--thorough`, `--statistic`, `--filter`, `--format`, `--out`,
/// `--save`, `--baseline`, `--threshold` and `--verify`. Settings that [args] leave
/// out come from an enclosing [BenchmarkSettings.apply].
///
/// A plain `void main()` needs no `runMain` when started by
/// `dart run microbench`, which passes the options in the
/// `MICROBENCH_ARGS` environment variable. `runMain` is what makes
/// `dart run my_benchmark.dart --quick` work too, and what writes files.
///
/// Files (`--out`, `--save`, `--baseline`) need `dart:io`; on the web,
/// redirect the output instead. An invalid option prints the usage and sets
/// exit code 64; a regression against `--baseline` sets exit code 1.
Future<void> runMain(List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final effective = effectiveArgs(args);
  final command = _parse(effective);
  if (command == null) {
    final bad = effective.firstWhere((a) => !isProgramOption(a));
    console.write('Invalid argument: $bad\n\n$_usage');
    platform.setExitCode(64);
    return;
  }
  if (command.help) {
    console.write(_usage);
    return;
  }
  final values = command.values;
  final outer = BenchmarkSettings.current;
  BenchmarkSettings parsed;
  try {
    parsed = _settings(values, outer.formats, base: outer.options);
  } on FormatException catch (e) {
    console.write('Invalid option: ${e.message}: ${e.source}\n\n$_usage');
    platform.setExitCode(64);
    return;
  }

  final outPath = values['--out'];
  final sink = outPath == null
      ? outer.out ?? console
      : platform.openOutput(outPath, echo: true);
  final tables = <Comparison>[];
  final settings = BenchmarkSettings(
    options: parsed.options ?? outer.options,
    filter: parsed.filter ?? outer.filter,
    renderer: parsed.renderer ?? outer.renderer,
    formats: outer.formats,
    out: sink,
    verify: parsed.verify || outer.verify,
    onComparison: (table) {
      tables.add(table);
      outer.onComparison?.call(table);
    },
  );
  try {
    await runZoned(
      () => settings.apply(() async {
        await body();
        await runDeclared();
      }),
      zoneValues: {runMainZoneKey: true},
    );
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
        threshold: double.parse(values['--threshold'] ?? '5') / 100,
      );
      sink.write('\nCompared with $baseline:\n\n${diff.render()}');
      if (diff.regressions.isNotEmpty) platform.setExitCode(1);
    }
  } finally {
    if (outPath != null) platform.closeOutput(sink);
  }
}
