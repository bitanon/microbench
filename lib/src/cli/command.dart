// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import '../comparison.dart';
import '../diff.dart';
import '../run_main.dart';
import 'runner.dart';

/// The usage text of [microbenchCommand].
const microbenchUsage = '''
Usage: dart run microbench [run] [options] [paths...] [-- program arguments...]
       dart run microbench diff [--threshold=PCT] <before.jsonl> <after.jsonl>
       dart run microbench help

run (the default)
  Compiles and runs benchmark programs. Give files, or directories to search
  for *_benchmark.dart files; with no paths, the runner searches benchmark/.
  --target=LIST       comma-separated: jit, aot, js, wasm (default: aot)
  --out-dir=DIR       where compiled files go (default: build/microbench)

  These options are passed to every program. Put custom arguments after --:
  the program receives them after a -- too, which microbench skips.
$programOptionsUsage

diff
  Compares two files written by --save, and exits with code 1 on a
  regression bigger than --threshold percent (default: 5). Cells that
  --update kept rather than measured again are counted, not listed.

Examples
  dart run microbench --quick
  dart run microbench --target=jit,aot,js --quick benchmark/string_benchmark.dart
  dart run microbench --save=before.jsonl
  dart run microbench diff before.jsonl after.jsonl
  dart run microbench --filter=utf8 --update=all.jsonl --save=all.jsonl --out=BENCHMARK.md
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
  if (command == 'help' || command == '--help' || command == '-h') {
    log(microbenchUsage);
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
    log('microbench: ${e.message}\n\n$microbenchUsage');
    return 64;
  } on ArgumentError catch (e) {
    log('microbench: ${e.message}: ${e.invalidValue}\n\n$microbenchUsage');
    return 64;
  } on FileSystemException catch (e) {
    log('microbench: ${e.message}: ${e.path}');
    if (e.path == 'benchmark' && command != 'diff') {
      log(firstBenchmarkHint);
    }
    return 1;
  }
}

Future<int> _run(List<String> args, void Function(String line) log) {
  var targets = ['aot'];
  var outDir = 'build/microbench';
  final paths = <String>[];
  final passed = <String>[];
  arguments:
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--':
        // Kept, so the program's microbench knows where its own arguments start.
        passed.addAll(args.skip(i));
        break arguments;
      case final arg when arg.startsWith('--target='):
        targets = arg.substring(9).split(',');
      case final arg when arg.startsWith('--out-dir='):
        outDir = arg.substring(10);
      case final arg when isProgramOption(arg):
        passed.add(arg);
      case final arg when arg.startsWith('-'):
        throw FormatException('unknown option $arg');
      case final arg:
        paths.add(arg);
    }
  }
  return runBenchmarks(
    paths.isEmpty ? ['benchmark'] : paths,
    targets: targets,
    arguments: passed,
    outputDir: outDir,
    log: log,
  );
}

int _diff(List<String> args, void Function(String line) log) {
  var threshold = 5.0;
  final files = <String>[];
  for (final arg in args) {
    switch (arg) {
      case _ when arg.startsWith('--threshold='):
        threshold = double.parse(arg.substring(12));
      case _ when arg.startsWith('-'):
        throw FormatException('unknown option $arg');
      default:
        files.add(arg);
    }
  }
  if (files case [final before, final after]) {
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
