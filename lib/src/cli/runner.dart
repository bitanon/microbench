// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import '../args.dart';
import '../environment.dart';
import '../frames.dart';
import '../run_main.dart';
import '../version.dart';

/// The runtimes a benchmark program can run on: `jit` (`dart run`), `aot`
/// (a native executable), `js` (dart2js on Node.js) and `wasm` (dart2wasm
/// on Node.js 22 or later).
const runTargets = ['jit', 'aot', 'js', 'wasm'];

/// Where `microbench init` writes [starterBenchmark], under the project
/// root.
const starterPath = 'benchmark/example_benchmark.dart';

/// The first benchmark program, which `microbench init` writes.
const starterBenchmark = r'''
import 'package:microbench/microbench.dart';

void main() {
  final words = List.generate(100, (i) => 'word$i');

  // Each benchmark returns its result, so the compiler cannot skip the work.
  // The first one is the baseline the others are compared with.
  suite('Join 100 words', () {
    benchmark('join', () => words.join(' '));
    benchmark('StringBuffer',
        () => (StringBuffer()..writeAll(words, ' ')).toString());
  });
}
''';

/// Shown when there is no benchmark program to run.
const firstBenchmarkHint = '''
The runner looks for *_benchmark.dart files under benchmark/.
To get started, run
  dart run microbench init
which writes $starterPath, then
  dart run microbench --quick''';

/// Shown when the folders searched hold [count] Dart files, none named
/// `*_benchmark.dart`; [example] is one of them.
String namedProgramHint(int count, String example) => '''
The runner looks for *_benchmark.dart files in a folder, and none of its
$count Dart files is named that way. Give the program's path instead:
  dart run microbench $example''';

/// The Dart files under the folders in [paths], sorted.
List<String> _dartFilesIn(List<String> paths) => [
      for (final path in paths)
        if (FileSystemEntity.isDirectorySync(path))
          for (final e in Directory(path).listSync(recursive: true))
            if (e is File && e.path.endsWith('.dart')) e.path,
    ]..sort();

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
  const RunCommand(this.executable, this.arguments, {this.files});

  /// The program to start.
  final String executable;

  /// Its arguments.
  final List<String> arguments;

  /// For a program compiled for the web, which cannot write files: the
  /// files it may write by printing them framed (see [FrameReader]), which
  /// the runner writes for it. `null` for a program that writes its own.
  final Set<String>? files;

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

/// The commit checked out in [project]: its hash, with `+dirty` when tracked
/// files have changed since; `null` outside a git repository, or when
/// [git] does not start.
Future<String?> gitCommit(String project, {String git = 'git'}) async {
  try {
    final head = await Process.run(git, const ['rev-parse', 'HEAD'],
        workingDirectory: project);
    if (head.exitCode != 0) return null;
    final status = await Process.run(
        git, const ['status', '--porcelain', '--untracked-files=no'],
        workingDirectory: project);
    final hash = '${head.stdout}'.trim();
    return '${status.stdout}'.trim().isEmpty ? hash : '$hash+dirty';
  } on ProcessException {
    return null;
  }
}

/// The steps that compile (if needed) and run the program [script] on
/// [target], one of [runTargets], passing it [arguments].
///
/// Compiled files go to [outputDir]. Programs compiled for the web get no
/// command-line arguments or environment variables, so `js` and `wasm`
/// pass [arguments] as the `microbench.args` define, and [commit], when
/// known, as `microbench.commit` (see [commitVariable]); `microbench` reads
/// them.
///
/// Throws:
/// - [ArgumentError] for an unknown [target].
List<RunStep> planRun(
  String script,
  String target, {
  List<String> arguments = const [],
  String outputDir = 'build/microbench',
  String? commit,
}) {
  final dart = Platform.resolvedExecutable;
  var name = script.split(RegExp(r'[\\/]')).last;
  if (name.endsWith('.dart')) name = name.substring(0, name.length - 5);
  final base = '$outputDir/$name';
  final defines = [
    '-Dmicrobench.args=${jsonEncode(arguments)}',
    if (commit != null) '-Dmicrobench.commit=$commit',
  ];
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
        RunCommand(dart,
            ['compile', 'js', '-O2', ...defines, '-o', '$base.js', script]),
        RunCommand('node', ['$base.run.cjs'], files: _savedFiles(arguments)),
      ],
    'wasm' => [
        WriteFile('$base.run.mjs', _wasmRunner(name)),
        RunCommand(dart,
            ['compile', 'wasm', '-O2', ...defines, '-o', '$base.wasm', script]),
        RunCommand('node', ['$base.run.mjs'], files: _savedFiles(arguments)),
      ],
    _ => throw ArgumentError.value(target, 'target', 'not one of $runTargets'),
  };
}

/// The files a program writes when given [arguments]: `--save` and each
/// `--out`; none when [arguments] are not a program's options.
Set<String> _savedFiles(List<String> arguments) {
  try {
    final parsed =
        parseArgs(arguments, const [...programOptions, ...otherOptions]);
    return {if (parsed['save'] case final save?) save, ...parsed.all('out')};
  } on FormatException {
    return const {};
  }
}

/// dart2js output expects the browser's `self` for its timers, and its
/// `Stopwatch` reads `window.performance.now()`, in microseconds. Without a
/// `window`, as on Node, it falls back to `Date.now()`, which moves in
/// steps of 1 ms. The SDK's own d8 preamble sets `window` the same way.
String _jsRunner(String name) => '''
globalThis.self = globalThis;
if (typeof globalThis.window == 'undefined') globalThis.window = globalThis;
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

/// The microbench version the Dart project in [directory] resolves, from
/// its `.dart_tool/package_config.json`; `null` when it has none, cannot be
/// read, or names no microbench with a version.
String? projectMicrobenchVersion(String directory) {
  final config = File('$directory/.dart_tool/package_config.json');
  if (!config.existsSync()) return null;
  final Object? json;
  try {
    json = jsonDecode(config.readAsStringSync());
  } on FormatException {
    return null;
  }
  if (json case {'packages': final List<Object?> packages}) {
    for (final package in packages) {
      if (package case {'name': 'microbench', 'rootUri': final String root}) {
        final pubspec = File.fromUri(config.absolute.uri
            .resolve(root.endsWith('/') ? root : '$root/')
            .resolve('pubspec.yaml'));
        if (!pubspec.existsSync()) return null;
        final version = RegExp(r'^version:\s*(\S+)', multiLine: true)
            .firstMatch(pubspec.readAsStringSync())
            ?.group(1);
        return version?.replaceAll('"', '').replaceAll("'", '');
      }
    }
  }
  return null;
}

/// `1.2` of `1.2.3`: the part of a version below which releases may break.

/// Runs every benchmark program in [paths] (see [findBenchmarks]) on each
/// of [targets], one at a time, and returns 0 if all succeed, else 1 (also
/// when there is no program to run).
///
/// A failed step stops that program on that target; the others still run.
/// Output goes to this terminal; a program compiled for the web prints the
/// files it writes, and the runner writes those that [arguments] name (see
/// [RunCommand.files]).
///
/// Parameters:
/// - [paths]: files and directories.
/// - [targets]: names from [runTargets].
/// - [arguments]: passed to every program, for example `--quick`, both on
///   its command line and in the `MICROBENCH_ARGS` environment variable,
///   which a plain `main` reads.
/// - [outputDir]: where compiled files go.
/// - [log]: receives a heading before each program, a line per failure,
///   and what a program compiled for the web prints but the files it writes.
/// - [project]: the project the programs belong to. When it resolves a
///   microbench of another major and minor version than this runner's, the
///   two may disagree on options and saved files, so nothing runs and the
///   exit code is 1.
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
  String project = '.',
}) async {
  final version = projectMicrobenchVersion(project);
  if (version != null && majorMinor(version) != majorMinor(packageVersion)) {
    log('This runner is microbench $packageVersion, but the project uses '
        "$version. Run the project's own runner: dart run microbench");
    return 1;
  }
  for (final target in targets) {
    if (!runTargets.contains(target)) {
      throw ArgumentError.value(target, 'target', 'not one of $runTargets');
    }
  }
  final scripts = findBenchmarks(paths);
  if (scripts.isEmpty) {
    log('No benchmark programs found in ${paths.join(', ')}');
    final others = _dartFilesIn(paths);
    // A file such as `_common.dart` is a library, not a program.
    final example = others.firstWhere(
        (path) => !path.split(RegExp(r'[/\\]')).last.startsWith('_'),
        orElse: () => '');
    log(example.isEmpty
        ? firstBenchmarkHint
        : namedProgramHint(others.length, example));
    return 1;
  }
  Directory(outputDir).createSync(recursive: true);
  final commit = await gitCommit(project);
  final environment = {
    'MICROBENCH_ARGS': jsonEncode(arguments),
    if (commit != null) commitVariable: commit,
  };
  var failed = 0;
  for (final script in scripts) {
    for (final target in targets) {
      final label = '$script ($target)';
      log('== $label ==');
      for (final step in planRun(script, target,
          arguments: arguments, outputDir: outputDir, commit: commit)) {
        final failure = await runStep(step,
            environment: environment, label: label, output: log);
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
///
/// A command shares this terminal, except one with [RunCommand.files]:
/// [output] gets each line of its standard output but the files it frames,
/// which are written.
///
/// Parameters:
/// - [step]: what to do.
/// - [environment]: variables added to a command's environment.
/// - [label]: the run, for a message.
/// - [output]: where the lines of a [RunCommand.files] command go.
Future<String?> runStep(
  RunStep step, {
  Map<String, String> environment = const {},
  String label = '',
  required void Function(String line) output,
}) async {
  switch (step) {
    case WriteFile(:final path, :final content):
      File(path).writeAsStringSync(content);
      return null;
    case RunCommand(:final executable, :final arguments, :final files):
      try {
        final process = await Process.start(
          executable,
          arguments,
          environment: environment,
          mode: files == null
              ? ProcessStartMode.inheritStdio
              : ProcessStartMode.normal,
        );
        if (files != null) {
          final reader = FrameReader(
            files,
            onLine: output,
            onFile: (path, text) => File(path)
              ..parent.createSync(recursive: true)
              ..writeAsStringSync(text),
          );
          await Future.wait([
            process.stdout
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .forEach(reader.add),
            stderr.addStream(process.stderr),
          ]);
          reader.close();
        }
        final code = await process.exitCode;
        return code == 0 ? null : 'Failed with exit code $code: $step';
      } on ProcessException catch (error) {
        return 'Failed to start $step for $label: ${error.message}';
      }
  }
}
