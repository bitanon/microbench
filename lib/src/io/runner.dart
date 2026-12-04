// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import 'first_benchmark_hint.dart';

/// The runtimes [planRun] can target: `jit` (`dart run`), `aot` (a native
/// executable), `js` (dart2js on Node.js) and `wasm` (dart2wasm on Node.js
/// 22 or later).
const runTargets = ['jit', 'aot', 'js', 'wasm'];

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

/// The steps that compile (if needed) and run the Dart program [script] on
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
        RunStep(
            dart, ['compile', 'js', '-O2', define, '-o', '$base.js', script]),
        RunStep('node', ['$base.js']),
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
      final files = [
        for (final e in Directory(path).listSync(recursive: true))
          if (e is File && e.path.endsWith('_benchmark.dart')) e.path,
      ]..sort();
      found.addAll(files);
    } else {
      throw FileSystemException('No such file or directory', path);
    }
  }
  return found;
}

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
///   which declared benchmarks in a plain `main` read.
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
  final plans = [
    for (final script in scripts)
      for (final target in targets)
        [
          script,
          target,
          planRun(script, target, arguments: arguments, outputDir: outputDir)
        ],
  ];
  Directory(outputDir).createSync(recursive: true);
  // For programs whose plain `main` cannot see its arguments.
  final environment = {'MICROBENCH_ARGS': jsonEncode(arguments)};
  var failed = 0;
  for (final plan in plans) {
    log('== ${plan[0]} (${plan[1]}) ==');
    for (final step in plan[2] as List<RunStep>) {
      final path = step.path;
      if (path != null) {
        File(path).writeAsStringSync(step.content!);
        continue;
      }
      late Process process;
      try {
        process = await Process.start(
          step.executable,
          step.arguments,
          environment: environment,
          mode: ProcessStartMode.inheritStdio,
        );
      } on ProcessException catch (error) {
        log('Failed to start $step for ${plan[0]} (${plan[1]}): ${error.message}');
        failed++;
        break;
      }
      final code = await process.exitCode;
      if (code != 0) {
        log('Failed with exit code $code: $step');
        failed++;
        break;
      }
    }
  }
  return failed == 0 ? 0 : 1;
}
