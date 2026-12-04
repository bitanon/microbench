// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';

import 'comparison.dart';
import 'diff.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderer.dart';
import 'settings.dart';
import 'suite.dart';

/// The usage text of [runMain].
const runMainUsage = '''
Options:
  --quick             short runs (BenchmarkOptions.quick)
  --thorough          long runs (BenchmarkOptions.thorough)
  --filter=REGEX      only rows whose "title / group / row" matches
  --format=FORMAT     text, markdown, html or json
                      (default: from the --out extension, else text)
  --out=FILE          write the tables to FILE as well as to the console
  --save=FILE         save all results as JSON lines, for --baseline
  --baseline=FILE     compare with saved results; exit code 1 on regressions
  --threshold=PCT     smallest change --baseline reports (default: 5)
  --verify            check that the rows of a group return equal results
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
/// Writing files (`--out`, `--save`, `--baseline`) needs `dart:io`; on the
/// web, redirect the output instead. An invalid option prints the usage and
/// sets exit code 64; a regression against `--baseline` sets exit code 1.
Future<void> runMain(List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final values = <String, String>{};
  for (final arg in effectiveArgs(args)) {
    if (arg == '-h' || arg == '--help') {
      console.write(runMainUsage);
      return;
    }
    final eq = arg.indexOf('=');
    final key = eq < 0 ? arg : arg.substring(0, eq);
    final flag = const ['--quick', '--thorough', '--verify'].contains(key);
    final option = const [
      '--filter',
      '--format',
      '--out',
      '--save',
      '--baseline',
      '--threshold',
    ].contains(key);
    if (flag != (eq < 0) || !(flag || option)) {
      console.write('Invalid argument: $arg\n\n$runMainUsage');
      platform.setExitCode(64);
      return;
    }
    values[key] = eq < 0 ? '' : arg.substring(eq + 1);
  }

  final outer = BenchmarkSettings.current;
  final outPath = values['--out'];
  final format = values['--format'] ?? _formatOf(outPath);
  final renderer = _renderers[format];
  final threshold = double.tryParse(values['--threshold'] ?? '5');
  if (renderer == null || threshold == null) {
    console.write('Invalid --format or --threshold\n\n$runMainUsage');
    platform.setExitCode(64);
    return;
  }

  final filter = values['--filter'];
  final sink = outPath == null
      ? outer.out ?? console
      : platform.openOutput(outPath, echo: true);
  final tables = <Comparison>[];
  final settings = BenchmarkSettings(
    options: values.containsKey('--thorough')
        ? BenchmarkOptions.thorough
        : values.containsKey('--quick')
            ? BenchmarkOptions.quick
            : outer.options,
    filter: filter == null ? outer.filter : RegExp(filter),
    renderer: values.containsKey('--format') || outPath != null
        ? renderer
        : outer.renderer ?? renderer,
    out: sink,
    verify: values.containsKey('--verify') || outer.verify,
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

const _renderers = <String, TableRenderer>{
  'text': TextTableRenderer(),
  'markdown': MarkdownTableRenderer(),
  'md': MarkdownTableRenderer(),
  'html': HtmlTableRenderer(),
  'json': JsonTableRenderer(),
};
