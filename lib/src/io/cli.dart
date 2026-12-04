// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import '../comparison.dart';
import '../diff.dart';
import 'runner.dart';

/// The usage text of [microbenchCommand].
const microbenchUsage = '''
Usage: dart run microbench [options] [paths...] [-- program arguments...]
       dart run microbench diff [options] <before.json> <after.json>

Commands:
  (none), or run [options] [paths...] [-- program arguments...]
      Runs benchmark programs: each file given, and every *_benchmark.dart
      under each directory (default: benchmark).
      --target=LIST   comma-separated: jit, aot, js, wasm (default: aot)
      --out-dir=DIR   where compiled files go (default: build/microbench)
      Arguments after -- go to every program, e.g. -- --quick --format=md

  diff [options] <before.json> <after.json>
      Compares results saved with --save, and exits with code 1 if any
      benchmark got slower.
      --threshold=PCT smallest change that counts (default: 5)

  help
      Shows this help.
''';

/// Runs the `microbench` command with [args] and returns its exit code.
///
/// Without a command name (`diff`, `help` or `run`) first, [args] are those
/// of `run`: `dart run microbench` runs every benchmark.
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
    return await _run(command == 'run' ? args.sublist(1) : args, log);
  } on FormatException catch (e) {
    log('microbench: ${e.message}\n\n$microbenchUsage');
    return 64;
  } on ArgumentError catch (e) {
    log('microbench: ${e.message}: ${e.invalidValue}\n\n$microbenchUsage');
    return 64;
  } on FileSystemException catch (e) {
    log('microbench: ${e.message}: ${e.path}');
    return 1;
  }
}

Future<int> _run(List<String> args, void Function(String line) log) {
  var targets = ['aot'];
  var outDir = 'build/microbench';
  final paths = <String>[];
  var passed = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      passed = args.sublist(i + 1);
      break;
    } else if (arg.startsWith('--target=')) {
      targets = arg.substring(9).split(',');
    } else if (arg.startsWith('--out-dir=')) {
      outDir = arg.substring(10);
    } else if (arg.startsWith('-')) {
      throw FormatException('unknown option $arg');
    } else {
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
    if (arg.startsWith('--threshold=')) {
      threshold = double.parse(arg.substring(12));
    } else if (arg.startsWith('-')) {
      throw FormatException('unknown option $arg');
    } else {
      files.add(arg);
    }
  }
  if (files.length != 2) {
    throw const FormatException('diff needs two files');
  }
  final diff = BenchmarkDiff(
    parseComparisons(File(files[0]).readAsStringSync()),
    parseComparisons(File(files[1]).readAsStringSync()),
    threshold: threshold / 100,
  );
  log(diff.render());
  return diff.regressions.isEmpty ? 0 : 1;
}
