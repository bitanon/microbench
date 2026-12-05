// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

/// The runtimes a benchmark program can run on: `jit` (`dart run`), `aot`
/// (a native executable), `js` (dart2js on Node.js) and `wasm` (dart2wasm
/// on Node.js 22 or later).
const runTargets = ['jit', 'aot', 'js', 'wasm'];

/// Shown when there is no benchmark program to run.
const firstBenchmarkHint = '''
The runner looks for *_benchmark.dart files under benchmark/.
To get started, save this as benchmark/example_benchmark.dart:

import 'package:microbench/microbench.dart';

void main() {
  benchmark('join words', () => ['hello', 'world'].join(' '));
}

Then, from the project root, run
  dart run microbench --quick''';

/// The benchmark programs in [paths]: each file as given, and every
/// `*_benchmark.dart` file under each directory, sorted.
///
/// Throws:
/// - [FileSystemException] if a path does not exist.
List<String> findBenchmarks(List<String> paths) {
  final found = <String>[];
  for (final path in paths) {
    if (FileSystemEntity.isFileSync(path)) {
      found.add(path);
    } else if (FileSystemEntity.isDirectorySync(path)) {
      found.addAll([
        for (final e in Directory(path).listSync(recursive: true))
          if (e is File && e.path.endsWith('_benchmark.dart')) e.path,
      ]..sort());
    } else {
      throw FileSystemException('No such file or directory', path);
    }
  }
  return found;
}

/// One command of a planned run, or a file to write first.
class RunStep {
  /// A command: [executable] with [arguments].
  const RunStep(this.executable, this.arguments)
      : path = null,
        content = null;

  /// Writes [content] to the file at [path].
  const RunStep.write(String this.path, String this.content)
      : executable = '',
        arguments = const [];

  /// The program to start; empty for a file write.
  final String executable;

  /// Its arguments.
  final List<String> arguments;

  /// The file to write, for a write step.
  final String? path;

  /// The text to write, for a write step.
  final String? content;

  @override
  String toString() =>
      path == null ? [executable, ...arguments].join(' ') : 'write $path';
}

/// The steps that compile (if needed) and run the program [script] on
/// [target], one of [runTargets], passing it [arguments].
///
/// Compiled files go to [outputDir]. Programs compiled for the web get no
/// command-line arguments, so `js` and `wasm` pass [arguments] as the
/// `microbench.args` define, which `runMain` reads.
///
/// Throws:
/// - [ArgumentError] for an unknown [target].
List<RunStep> planRun(
  String script,
  String target, {
  List<String> arguments = const [],
  String outputDir = 'build/microbench',
}) {
  final dart = Platform.resolvedExecutable;
  var name = script.split(RegExp(r'[\\/]')).last;
  if (name.endsWith('.dart')) name = name.substring(0, name.length - 5);
  final base = '$outputDir/$name';
  final define = '-Dmicrobench.args=${jsonEncode(arguments)}';
  switch (target) {
    case 'jit':
      return [
        RunStep(dart, ['run', script, ...arguments])
      ];
    case 'aot':
      final exe = Platform.isWindows ? '$base.exe' : base;
      return [
        RunStep(dart, ['compile', 'exe', script, '-o', exe]),
        RunStep(File(exe).absolute.path, arguments),
      ];
    case 'js':
      return [
        RunStep.write('$base.run.cjs', _jsRunner(name)),
        RunStep(
            dart, ['compile', 'js', '-O2', define, '-o', '$base.js', script]),
        RunStep('node', ['$base.run.cjs']),
      ];
    case 'wasm':
      return [
        RunStep.write('$base.run.mjs', _wasmRunner(name)),
        RunStep(dart,
            ['compile', 'wasm', '-O2', define, '-o', '$base.wasm', script]),
        RunStep('node', ['$base.run.mjs']),
      ];
  }
  throw ArgumentError.value(target, 'target', 'not one of $runTargets');
}

/// dart2js output expects the browser's `self` for its timers.
String _jsRunner(String name) => '''
globalThis.self = globalThis;
require('./$name.js');
''';

String _wasmRunner(String name) => '''
import { readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const dir = dirname(fileURLToPath(import.meta.url));
const bytes = await readFile(join(dir, '$name.wasm'));
const { compile } = await import(pathToFileURL(join(dir, '$name.mjs')).href);
const app = await (await compile(bytes)).instantiate({});
await app.invokeMain();
''';

/// Runs every benchmark program in [paths] (see [findBenchmarks]) on each
/// of [targets], one at a time, and returns 0 if all succeed, else 1 (also
/// when there is no program to run).
///
/// A failed step stops that program on that target; the others still run.
/// Output goes straight to this terminal.
///
/// Parameters:
/// - [paths]: files and directories.
/// - [targets]: names from [runTargets].
/// - [arguments]: passed to every program, for example `--quick`, both on
///   its command line and in the `MICROBENCH_ARGS` environment variable,
///   which a plain `main` reads.
/// - [outputDir]: where compiled files go.
/// - [log]: receives a heading before each program and a line per failure.
///
/// Throws:
/// - [ArgumentError] for an unknown target.
/// - [FileSystemException] if a path does not exist.
Future<int> runBenchmarks(
  List<String> paths, {
  List<String> targets = const ['aot'],
  List<String> arguments = const [],
  String outputDir = 'build/microbench',
  void Function(String line) log = print,
}) async {
  for (final target in targets) {
    if (!runTargets.contains(target)) {
      throw ArgumentError.value(target, 'target', 'not one of $runTargets');
    }
  }
  final scripts = findBenchmarks(paths);
  if (scripts.isEmpty) {
    log('No benchmark programs found in ${paths.join(', ')}');
    log(firstBenchmarkHint);
    return 1;
  }
  Directory(outputDir).createSync(recursive: true);
  final environment = {'MICROBENCH_ARGS': jsonEncode(arguments)};
  var failed = 0;
  for (final script in scripts) {
    for (final target in targets) {
      final label = '$script ($target)';
      log('== $label ==');
      for (final step in planRun(script, target,
          arguments: arguments, outputDir: outputDir)) {
        final path = step.path;
        if (path != null) {
          File(path).writeAsStringSync(step.content!);
          continue;
        }
        int code;
        try {
          final process = await Process.start(
            step.executable,
            step.arguments,
            environment: environment,
            mode: ProcessStartMode.inheritStdio,
          );
          code = await process.exitCode;
        } on ProcessException catch (error) {
          log('Failed to start $step for $label: ${error.message}');
          failed++;
          break;
        }
        if (code != 0) {
          log('Failed with exit code $code: $step');
          failed++;
          break;
        }
      }
    }
  }
  return failed == 0 ? 0 : 1;
}
