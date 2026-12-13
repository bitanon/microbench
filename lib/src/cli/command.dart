// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import '../args.dart';
import '../comparison.dart';
import '../diff.dart';
import '../run_main.dart';
import '../version.dart';
import 'runner.dart';

const _runner = 'Runner (run only)';

/// The options of `run`: those it passes to the programs, and its own.
const _runOptions = [
  ...programOptions,
  OptionSpec('target',
      abbr: 't',
      valueName: 'LIST',
      section: _runner,
      help: 'comma-separated jit, aot, js, wasm or all (default: aot)'),
  OptionSpec('out-dir',
      valueName: 'DIR',
      section: _runner,
      help: 'where compiled files go (default: build/microbench)'),
  ...otherOptions,
];

/// The options `run` keeps to itself.
const _runnerOnly = {'target', 'out-dir'};

/// The usage text of [microbenchCommand].
String microbenchUsage() => '''
Usage: dart run microbench [run] [options] [paths...] [-- program arguments...]
       dart run microbench diff [--threshold=PCT] <before.jsonl> <after.jsonl>
       dart run microbench help

run (the default) compiles and runs benchmark programs: each file given,
and every *_benchmark.dart file under each directory given, or under
benchmark/ when no path is given. It passes the options other than its own
to every program, and everything after -- too, which the program receives
after a -- that microbench skips.

diff compares two files written by --save, and exits with code 1 on a
regression bigger than --threshold percent (default: 5). Cells that
--update kept rather than measured again are counted, not listed.

${usageOf(_runOptions)}
Examples
  dart run microbench -q
  dart run microbench -t jit,aot,js -q benchmark/string_benchmark.dart
  dart run microbench -s before.jsonl
  dart run microbench diff before.jsonl after.jsonl
  dart run microbench -f utf8 --update=all.jsonl -o BENCHMARK.md
''';

/// Runs the `microbench` command with [args] and returns its exit code.
///
/// Without a command name (`run`, `diff` or `help`) first, [args]
/// are those of `run`: `dart run microbench` runs every benchmark.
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
    if (command == 'pool') {
      throw const FormatException('pool was removed in 0.10.0; to pool the '
          'samples of several processes, run with --processes=N');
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
    if (e.path == 'benchmark' && command != 'diff') {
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

int _diff(List<String> args, void Function(String line) log) {
  final parsed = parseArgs(
    args,
    [
      for (final o in programOptions)
        if (o.name == 'threshold') o,
      ...otherOptions,
    ],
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
    log(diff.render());
    return diff.regressions.isEmpty ? 0 : 1;
  }
  throw const FormatException('diff needs two files');
}
