// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import '../comparison.dart';
import '../diff.dart';
import '../pool.dart';
import '../run_main.dart';
import 'runner.dart';

/// The usage text of [microbenchCommand].
const microbenchUsage = '''
Usage: dart run microbench [run] [options] [paths...] [-- program arguments...]
       dart run microbench diff [--threshold=PCT] <before.jsonl> <after.jsonl>
       dart run microbench pool [--format=FORMAT] [--out=FILE] [--save=FILE] <a.jsonl> <b.jsonl>...
       dart run microbench help

run (the default)
  Compiles and runs benchmark programs. Give files, or directories to search
  for *_benchmark.dart files; with no paths, the runner searches benchmark/.
  --target=LIST       comma-separated: jit, aot, js, wasm (default: aot)
  --out-dir=DIR       where compiled files go (default: build/microbench)

  These options are passed to every program. Put custom arguments after --:
  the program receives them after a -- too, which runMain skips.
$programOptionsUsage

diff
  Compares two files written by --save, and exits with code 1 on a
  regression bigger than --threshold percent (default: 5). Cells that
  --update kept rather than measured again are counted, not listed.

pool
  Pools files written by --save in separate runs of the same program: each
  cell gets the samples of every run. Writes the tables like a program does
  (--format, --out, --save; text by default).

Examples
  dart run microbench --quick
  dart run microbench --target=jit,aot,js --quick benchmark/string_benchmark.dart
  dart run microbench --save=before.jsonl
  dart run microbench diff before.jsonl after.jsonl
  dart run microbench --filter=utf8 --update=all.jsonl --save=all.jsonl --out=BENCHMARK.md
  dart run microbench pool --out=BENCHMARK.md run1.jsonl run2.jsonl run3.jsonl
''';

/// Runs the `microbench` command with [args] and returns its exit code.
///
/// Without a command name (`run`, `diff`, `pool` or `help`) first, [args]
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
    if (command == 'pool') return _pool(args.sublist(1), log);
    return await _run(command == 'run' ? args.sublist(1) : args, log);
  } on FormatException catch (e) {
    log('microbench: ${e.message}\n\n$microbenchUsage');
    return 64;
  } on ArgumentError catch (e) {
    log('microbench: ${e.message}: ${e.invalidValue}\n\n$microbenchUsage');
    return 64;
  } on FileSystemException catch (e) {
    log('microbench: ${e.message}: ${e.path}');
    if (e.path == 'benchmark' && command != 'diff' && command != 'pool') {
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
        // Kept, so the program's runMain knows where its own arguments start.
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
      parseComparisons(File(before).readAsStringSync()),
      parseComparisons(File(after).readAsStringSync()),
      threshold: threshold / 100,
    );
    log(diff.render());
    return diff.regressions.isEmpty ? 0 : 1;
  }
  throw const FormatException('diff needs two files');
}

int _pool(List<String> args, void Function(String line) log) {
  String? format;
  String? out;
  String? save;
  final files = <String>[];
  for (final arg in args) {
    switch (arg) {
      case _ when arg.startsWith('--format='):
        format = arg.substring(9);
      case _ when arg.startsWith('--out='):
        out = arg.substring(6);
      case _ when arg.startsWith('--save='):
        save = arg.substring(7);
      case _ when arg.startsWith('-'):
        throw FormatException('unknown option $arg');
      default:
        files.add(arg);
    }
  }
  if (files.length < 2) {
    throw const FormatException('pool needs two or more files');
  }
  final renderer = commandRenderer(format, out);
  final tables = poolComparisons([
    for (final file in files) parseComparisons(File(file).readAsStringSync()),
  ]);
  final text = tables.map(renderer.render).join();
  log(text.trimRight());
  if (out != null) File(out).writeAsStringSync(text);
  if (save != null) {
    File(save).writeAsStringSync(
        tables.map((t) => '${jsonEncode(t.toJson())}\n').join());
  }
  return 0;
}
