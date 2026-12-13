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

/// One step of a planned run: a [RunCommand], or a [WriteFile] it needs.
sealed class RunStep {
  const RunStep();
}

/// Starts [executable] with [arguments].
final class RunCommand extends RunStep {
  /// Creates the step.
  const RunCommand(this.executable, this.arguments);

  /// The program to start.
  final String executable;

  /// Its arguments.
  final List<String> arguments;

  @override
  String toString() => [executable, ...arguments].join(' ');
}

/// Writes [content] to the file at [path].
final class WriteFile extends RunStep {
  /// Creates the step.
  const WriteFile(this.path, this.content);

  /// The file to write.
  final String path;

  /// The text to write.
  final String content;

  @override
  String toString() => 'write $path';
}

/// The steps that compile (if needed) and run the program [script] on
/// [target], one of [runTargets], passing it [arguments].
///
/// Compiled files go to [outputDir]. Programs compiled for the web get no
/// command-line arguments, so `js` and `wasm` pass [arguments] as the
/// `microbench.args` define, which `microbench` reads.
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
  final exe = Platform.isWindows ? '$base.exe' : base;
  return switch (target) {
    'jit' => [
        RunCommand(dart, ['run', script, ...arguments])
      ],
    'aot' => [
        RunCommand(dart, ['compile', 'exe', script, '-o', exe]),
        RunCommand(File(exe).absolute.path, arguments),
      ],
    'js' => [
        WriteFile('$base.run.cjs', _jsRunner(name)),
        RunCommand(
            dart, ['compile', 'js', '-O2', define, '-o', '$base.js', script]),
        RunCommand('node', ['$base.run.cjs']),
      ],
    'wasm' => [
        WriteFile('$base.run.mjs', _wasmRunner(name)),
        RunCommand(dart,
            ['compile', 'wasm', '-O2', define, '-o', '$base.wasm', script]),
        RunCommand('node', ['$base.run.mjs']),
      ],
    _ => throw ArgumentError.value(target, 'target', 'not one of $runTargets'),
  };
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
        final failure = await _perform(step, environment, label);
        if (failure != null) {
          log(failure);
          failed++;
          break;
        }
      }
    }
  }
  return failed == 0 ? 0 : 1;
}

/// Performs [step] of the run named [label]: a message if it failed, else
/// `null`.
Future<String?> _perform(
  RunStep step,
  Map<String, String> environment,
  String label,
) async {
  switch (step) {
    case WriteFile(:final path, :final content):
      File(path).writeAsStringSync(content);
      return null;
    case RunCommand(:final executable, :final arguments):
      try {
        final process = await Process.start(
          executable,
          arguments,
          environment: environment,
          mode: ProcessStartMode.inheritStdio,
        );
        final code = await process.exitCode;
        return code == 0 ? null : 'Failed with exit code $code: $step';
      } on ProcessException catch (error) {
        return 'Failed to start $step for $label: ${error.message}';
      }
  }
}
