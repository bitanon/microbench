// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import '../args.dart';
import '../comparison.dart';
import '../diff.dart';
import '../renderers.dart';
import '../run_main.dart';
import '../version.dart';
import 'runner.dart';

const _runner = 'Runner (run only)';

/// The options `run` keeps to itself.
const _runnerOptions = [
  OptionSpec('target',
      abbr: 't',
      valueName: 'LIST',
      section: _runner,
      help: 'comma-separated jit, aot, js, wasm or all (default: aot)'),
  OptionSpec('out-dir',
      valueName: 'DIR',
      section: _runner,
      help: 'where compiled files go (default: build/microbench)'),
];

/// The options of `run`: those it passes to the programs, and its own.
const _runOptions = [...programOptions, ..._runnerOptions, ...otherOptions];

/// The options `run` keeps to itself.
const _runnerOnly = {'target', 'out-dir'};

/// The program options `report` takes: those of the output.
const _reportNames = {'out', 'format', 'units', 'time-unit', 'fail-on-warning'};

const _diffSection = 'Comparing (diff only)';

/// The options of `diff`.
const _diffOptions = [
  OptionSpec('threshold',
      valueName: 'PCT',
      section: _diffSection,
      help: 'the smallest change that counts, in percent (default: 5)'),
  OptionSpec('format',
      valueName: 'FORMAT',
      allowed: ['text', 'md', 'markdown', 'json'],
      section: _diffSection,
      help: 'text, md (for a pull request comment) or json (default: from '
          '--out, else text)'),
  OptionSpec('out',
      abbr: 'o',
      valueName: 'FILE',
      section: _diffSection,
      help: 'also write the comparison to FILE'),
];

/// The usage text of [microbenchCommand].
String microbenchUsage() => '''
Usage: dart run microbench [run] [options] [paths...] [-- program arguments...]
       dart run microbench report [-o FILE]... [output options] <run.jsonl>
       dart run microbench diff [diff options] <before.jsonl> <after.jsonl>
       dart run microbench init
       dart run microbench help

run (the default) compiles and runs benchmark programs: each file given,
and every *_benchmark.dart file under each directory given, or under
benchmark/ when no path is given. It passes the options other than its own
to every program, and everything after -- too, which the program receives
after a -- that microbench skips. With several programs, the runner writes
the files of --save, --update and --out from the tables of all of them,
and each program compares only with its own tables of --baseline. These
files take one target at a time.

report writes the tables of a file that --save wrote, without measuring
again: to standard output and to each --out, in another format or other
units. It takes the Output options but --progress, and --fail-on-warning,
and ends with the machine the tables were measured on.

diff compares two files written by --save, and exits with code 1 on a
regression bigger than --threshold percent. Cells that --update kept
rather than measured again are counted, not listed.

init writes a first benchmark, $starterPath, in the
current folder, and the commands to run next. It never writes over a file.

${usageOf(const [
          ...programOptions,
          ..._runnerOptions,
          ..._diffOptions,
          ...otherOptions
        ])}
Examples
  dart run microbench -q
  dart run microbench -t jit,aot,js -q benchmark/string_benchmark.dart
  dart run microbench -s before.jsonl
  dart run microbench diff before.jsonl after.jsonl
  dart run microbench diff -o diff.md before.jsonl after.jsonl
  dart run microbench -f utf8 --update=all.jsonl -o BENCHMARK.md
  dart run microbench report --units=iec -o BENCHMARK.md all.jsonl
''';

/// Runs the `microbench` command with [args] and returns its exit code.
///
/// Without a command name (`run`, `report`, `diff`, `init` or `help`)
/// first, [args] are those of `run`: `dart run microbench` runs every
/// benchmark.
///
/// Parameters:
/// - [args]: the command line.
/// - [log]: receives every line of output.
Future<int> microbenchCommand(
  List<String> args, {
  void Function(String line) log = print,
}) async {
  final command = args.isEmpty ? '' : args.first;
  if (command == 'help') {
    log(microbenchUsage());
    return 0;
  }
  try {
    if (command == 'diff') return _diff(args.sublist(1), log);
    if (command == 'report') return _report(args.sublist(1), log);
    if (command == 'init') return _init(args.sublist(1), log);
    if (command == 'pool') {
      throw const FormatException('pool was removed in 0.10.0: '
          '--processes=N pools the samples of several processes in one run, '
          'and report writes a saved run again');
    }
    return await _run(command == 'run' ? args.sublist(1) : args, log);
  } on FormatException catch (e) {
    log('microbench: ${usageProblem(e)}\n\n${microbenchUsage()}');
    return 64;
  } on ArgumentError catch (e) {
    log('microbench: ${e.message}: ${e.invalidValue}\n\n${microbenchUsage()}');
    return 64;
  } on FileSystemException catch (e) {
    log('microbench: ${e.message}: ${e.path}');
    if (e.path == 'benchmark' && command != 'diff' && command != 'report') {
      log(firstBenchmarkHint);
    }
    return 1;
  }
}

/// What `--help` or `--version` in [args] prints; `null` for neither.
String? _helpOrVersion(ParsedArgs args) => args.has('help')
    ? microbenchUsage()
    : args.has('version')
        ? 'microbench $packageVersion'
        : null;

Future<int> _run(List<String> args, void Function(String line) log) async {
  final parsed = parseArgs(args, _runOptions, positionals: true);
  if (_helpOrVersion(parsed) case final text?) {
    log(text);
    return 0;
  }
  final target = parsed['target'] ?? 'aot';
  return runBenchmarks(
    parsed.positionals.isEmpty ? ['benchmark'] : parsed.positionals,
    targets: target == 'all' ? runTargets : target.split(','),
    // The program's microbench knows its own arguments by the `--` kept.
    arguments: [...parsed.canonical(except: _runnerOnly), ...parsed.rest],
    outputDir: parsed['out-dir'] ?? 'build/microbench',
    log: log,
  );
}

/// Logs [text] without its final newline, which [log] adds.
void _logText(void Function(String line) log, String text) =>
    log(text.endsWith('\n') ? text.substring(0, text.length - 1) : text);

/// Writes [text] to the file at [path], creating its folder.
void _write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

int _diff(List<String> args, void Function(String line) log) {
  final parsed = parseArgs(
    args,
    const [..._diffOptions, ...otherOptions],
    positionals: true,
  );
  if (_helpOrVersion(parsed) case final text?) {
    log(text);
    return 0;
  }
  final text = parsed['threshold'] ?? '5';
  final threshold = double.tryParse(text);
  if (threshold == null) throw FormatException('invalid --threshold', text);
  if (parsed.positionals case [final before, final after]) {
    final diff = BenchmarkDiff(
      Comparison.parseAll(File(before).readAsStringSync()),
      Comparison.parseAll(File(after).readAsStringSync()),
      threshold: threshold / 100,
    );
    final out = parsed['out'];
    final format = parsed['format'] ??
        (out == null ? 'text' : formatOfPath(out, const {}));
    final rendered = switch (format) {
      'md' || 'markdown' => diff.renderMarkdown(),
      'json' =>
        '${const JsonEncoder.withIndent('  ').convert(diff.toJson())}\n',
      _ => diff.render(),
    };
    _logText(log, rendered);
    if (out != null) _write(out, rendered);
    return diff.regressions.isEmpty ? 0 : 1;
  }
  throw const FormatException('diff needs two files');
}

int _report(List<String> args, void Function(String line) log) {
  final parsed = parseArgs(
    args,
    [
      for (final o in programOptions)
        if (_reportNames.contains(o.name)) o,
      ...otherOptions,
    ],
    positionals: true,
  );
  if (_helpOrVersion(parsed) case final text?) {
    log(text);
    return 0;
  }
  if (parsed.positionals case [final path]) {
    final (:bytes, :time) = unitsOf(parsed);
    final tables = [
      for (final t in Comparison.parseAll(File(path).readAsStringSync()))
        t.inUnits(bytes: bytes, time: time),
    ];
    final environment = measuredOn(tables);
    final outs = parsed.all('out');
    final format = parsed['format'];
    String render(Renderer renderer) =>
        renderReport(tables, renderer, environment);
    Renderer named(String name) => rendererNamed(name, const {});
    // Rich on a terminal that shows ANSI escapes, when nothing picks a
    // format.
    _logText(
        log,
        render(switch ((format, outs)) {
          (final f?, _) => named(f),
          (null, [final first, ...]) => named(formatOfPath(first, const {})),
          (null, _) => terminalRenderer() ?? const TextRenderer(),
        }));
    for (final out in outs) {
      _write(out, render(named(format ?? formatOfPath(out, const {}))));
    }
    return parsed.has('fail-on-warning') &&
            tables.any((t) => t.warnings.isNotEmpty)
        ? 1
        : 0;
  }
  throw const FormatException('report needs one file');
}

/// Whether a `pubspec.yaml` in [root] lists microbench as a dependency.
bool _dependsOnMicrobench(String root) {
  final pubspec = File('$root${Platform.pathSeparator}pubspec.yaml');
  return pubspec.existsSync() &&
      RegExp(r'^\s+microbench:', multiLine: true)
          .hasMatch(pubspec.readAsStringSync());
}

/// Writes [starterPath] in the current folder, then the commands to run
/// next; asks to add microbench first when `pubspec.yaml` does not list it.
///
/// Throws:
/// - [FileSystemException] if the file exists.
int _init(List<String> args, void Function(String line) log) {
  final parsed = parseArgs(args, otherOptions);
  if (_helpOrVersion(parsed) case final text?) {
    log(text);
    return 0;
  }
  final root = Directory.current.path;
  final file =
      File([root, ...starterPath.split('/')].join(Platform.pathSeparator));
  if (file.existsSync()) {
    throw const FileSystemException(
        'init leaves an existing file alone', starterPath);
  }
  _write(file.path, starterBenchmark);
  log('Wrote $starterPath.');
  if (!_dependsOnMicrobench(root)) {
    log('Add microbench to the project first:\n'
        '  dart pub add dev:microbench');
  }
  log('''
Then, from the project root:
  dart run microbench --quick                 measure it
  dart run microbench --full -s before.jsonl  measure carefully, and save
  dart run microbench -b before.jsonl         after a change, compare''');
  return 0;
}
