part of 'runner.dart';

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
