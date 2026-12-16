// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../args.dart';
import '../comparison.dart';
import '../diff.dart';
import '../environment.dart';
import '../frames.dart';
import '../pool.dart' show isProgramTable, poolRuns, replaceProgramTables;
import '../progress.dart' show Progress, childLinePrefix;
import '../renderers.dart';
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

/// The name the runner gives the program [script] (see [programVariable]):
/// its path from the folder [project], with `/` between folders, or its
/// absolute path when it is outside [project].
String programName(String script, {String project = '.'}) {
  final file = File(script).absolute.uri.normalizePath();
  final root = Directory(project).absolute.uri.normalizePath().path;
  return file.path.startsWith(root)
      ? Uri.decodeComponent(file.path.substring(root.length))
      : file.toFilePath().replaceAll(r'\', '/');
}

/// The file name of [script] without its folders and `.dart`.
String _baseName(String script) {
  final name = script.split(RegExp(r'[\\/]')).last;
  return name.endsWith('.dart') ? name.substring(0, name.length - 5) : name;
}

/// The steps that compile (if needed) and run the program [script] on
/// [target], one of [runTargets], passing it [arguments].
///
/// Compiled files go to [outputDir]. Programs compiled for the web get no
/// command-line arguments or environment variables, so `js` and `wasm`
/// pass [arguments] as the `microbench.args` define, [commit], when known,
/// as `microbench.commit` (see [commitVariable]), and [program] as
/// `microbench.program` (see [programVariable]); `microbench` reads them.
/// With [share], they compile the program as one of [share] processes that
/// measure together, which the runner starts and pools since a program on
/// the web cannot start itself again (see [poolProcesses]):
/// `microbench.share` gives it its share of each measurement, and
/// `microbench.progress` has it print its progress for the runner. Nor can
/// it see the terminal or the environment, so [columns], the width of the
/// terminal that shows rich tables (see [terminalRenderer]), goes as
/// `microbench.columns`, and without [color] (see `NO_COLOR`),
/// `microbench.color` is false: the program then shows its tables as a
/// native program does there.
///
/// Throws:
/// - [ArgumentError] for an unknown [target].
List<RunStep> planRun(
  String script,
  String target, {
  List<String> arguments = const [],
  String outputDir = 'build/microbench',
  String? commit,
  String? program,
  int? share,
  int? columns,
  bool color = true,
}) {
  final dart = Platform.resolvedExecutable;
  final name = _baseName(script);
  final base = '$outputDir/$name';
  final defines = [
    '-Dmicrobench.args=${jsonEncode(arguments)}',
    if (commit != null) '-Dmicrobench.commit=$commit',
    if (program != null) '-Dmicrobench.program=$program',
    if (share != null) ...[
      '-Dmicrobench.share=$share',
      '-Dmicrobench.progress=true',
    ],
    if (columns != null) '-Dmicrobench.columns=$columns',
    if (!color) '-Dmicrobench.color=false',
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
/// Every program gets its name (see [programName]) in the
/// `MICROBENCH_PROGRAM` environment variable, which `microbench` saves with
/// its tables, so that `--baseline` and `--update` find a program's own
/// tables in a file that holds those of several programs.
///
/// With several programs, the runner writes the files of `--save`,
/// `--update` and `--out` itself, since each program would write them
/// afresh: each program saves its tables to a file of its own in
/// [outputDir], and after the last one the runner puts each program's
/// tables in the file of `--save` in the order they ran; with `--update`,
/// in the file it updates, in place of those the program saved before (see
/// `replaceProgramTables`). Each `--out` is then written from all the
/// tables in its format (see [formatOfPath]), with the built-in renderers
/// only, and without the text the programs print between their tables.
/// Nothing is written when no program saved its tables.
///
/// A program on `js` or `wasm` cannot start itself again, so when
/// [arguments] ask for several processes (`--processes`, or `--full`), the
/// runner starts them and pools them (see [poolProcesses]), and reports the
/// pooled tables itself (see [reportPooled]), without the text the program
/// prints between them. Not with `--list` or `--update`, which the program
/// handles, or refuses, in one process.
///
/// Nor can it read files, so the runner compares its run with `--baseline`
/// itself, as the program does on a native runtime: it reads the file
/// before anything runs, has the program save its tables instead, and
/// logs how they differ from those of the program in the file. A cell
/// slower by more than `--threshold` fails the run.
///
/// Parameters:
/// - [paths]: files and directories.
/// - [targets]: names from [runTargets].
/// - [arguments]: passed to every program, for example `--quick`, both on
///   its command line and in the `MICROBENCH_ARGS` environment variable,
///   which a plain `main` reads.
/// - [outputDir]: where compiled files go.
/// - [log]: receives a heading before each program, a line per failure,
///   what a program compiled for the web prints but the files it writes,
///   and a line for each file the runner writes.
/// - [project]: the project the programs belong to. When it resolves a
///   microbench of another major and minor version than this runner's, the
///   two may disagree on options and saved files, so nothing runs and the
///   exit code is 1.
///
/// Throws:
/// - [ArgumentError] for an unknown target.
/// - [FormatException] if [arguments] give `--save`, `--update` or `--out`
///   with more than one target, since one file holds the tables of one
///   runtime, or give several programs `--out` with a `--format` that is not
///   built in; or, for a run the runner pools or compares, give an invalid
///   option, a `--format` that is not built in or a `--baseline` file that
///   is not a saved run.
/// - [FileSystemException] if a path, or the file of a `--baseline` the
///   runner compares, does not exist.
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
  final files = _RunFiles.of(arguments);
  if (files != null && targets.length > 1) {
    throw const FormatException('a file of --save, --update or --out holds '
        "one target's tables: run each target with its own file");
  }
  for (final target in targets) {
    if (_pooledRun(target, arguments) case (:final options, processes: _)?) {
      _checkPooled(options);
    }
  }
  final baseline = targets.any(_onWeb) ? _Baseline.of(arguments) : null;
  // How the runner shows tables, and tells a program on the web to.
  final terminal = terminalRenderer();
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
  // With several programs, each saves its tables for the runner to join.
  final joined = scripts.length > 1 ? files : null;
  joined?.checkFormat();
  Directory(outputDir).createSync(recursive: true);
  final commit = await gitCommit(project);
  var failed = 0;
  for (var i = 0; i < scripts.length; i++) {
    final script = scripts[i];
    final program = programName(script, project: project);
    final part = File('$outputDir/${i + 1}-${_baseName(script)}.jsonl');
    if (joined != null && part.existsSync()) part.deleteSync();
    final args =
        joined == null ? arguments : joined.programArguments(part.path);
    final environment = {
      'MICROBENCH_ARGS': jsonEncode(args),
      programVariable: program,
      if (commit != null) commitVariable: commit,
    };
    for (final target in targets) {
      final label = '$script ($target)';
      log('== $label ==');
      final compared = _onWeb(target) ? baseline : null;
      final failure = switch (_pooledRun(target, args)) {
        final pooled? => await _measurePooled(script, target, pooled,
            baseline: compared,
            terminal: terminal,
            outputDir: outputDir,
            commit: commit,
            program: program,
            environment: environment,
            label: label,
            log: log),
        null => await _measureOnce(script, target, args,
            baseline: compared,
            terminal: terminal,
            outputDir: outputDir,
            commit: commit,
            program: program,
            environment: environment,
            label: label,
            log: log),
      };
      if (failure != null) {
        log(failure);
        failed++;
      }
    }
    // Saved even when it failed, as on a regression against --baseline.
    if (joined != null && part.existsSync()) {
      joined.add(program, part.readAsStringSync());
    }
  }
  joined?.write(log);
  return failed == 0 ? 0 : 1;
}

/// The files of `--save`, `--update` and `--out` in the arguments of a run,
/// which the runner writes itself when it runs several programs (see
/// [runBenchmarks]).
final class _RunFiles {
  _RunFiles(this._options);

  /// The files [arguments] name; `null` when they name none, or are not a
  /// program's options, which the programs then refuse themselves.
  static _RunFiles? of(List<String> arguments) {
    try {
      final options =
          parseArgs(arguments, const [...programOptions, ...otherOptions]);
      return const ['save', 'update', 'out'].any(options.has)
          ? _RunFiles(options)
          : null;
    } on FormatException {
      return null;
    }
  }

  final ParsedArgs _options;

  /// Each program that saved its tables, with those tables.
  final _saved = <({String program, List<Comparison> tables})>[];

  List<String> get _outs => _options.all('out');

  /// Refuses a `--format` for `--out` that the runner cannot render.
  ///
  /// Throws:
  /// - [FormatException] if it is not a built-in one.
  void checkFormat() {
    final format = _options['format'];
    if (_outs.isEmpty || format == null) return;
    try {
      rendererNamed(format, const {});
    } on FormatException {
      throw FormatException(
          'with several programs, --out takes a built-in --format', format);
    }
  }

  /// The arguments of one program: those of the run, but saving its tables
  /// to [part]. Without `--out`, which the runner writes, the program shows
  /// its tables in the format the first `--out` picked.
  List<String> programArguments(String part) => [
        ..._options.canonical(except: const {'save', 'out'}),
        '--save=$part',
        if (_outs.isNotEmpty && !_options.has('format'))
          '--format=${formatOfPath(_outs.first, const {})}',
        ..._options.rest,
      ];

  /// Takes the tables of [program] in [text], what it saved. With
  /// `--update`, it saved the other tables of the file too.
  void add(String program, String text) => _saved.add((
        program: program,
        tables: [
          for (final t in Comparison.parseAll(text))
            if (t.environment['program'] == program) t,
        ],
      ));

  /// Writes the files from the tables of each program, and logs each to
  /// [log]; nothing when no program saved its tables.
  void write(void Function(String line) log) {
    if (_saved.isEmpty) return;
    final update = _options['update'];
    var all = update == null
        ? <Comparison>[]
        : Comparison.parseAll(File(update).readAsStringSync());
    for (final (:program, :tables) in _saved) {
      all = replaceProgramTables(all, tables, program);
    }
    final from = 'from ${_saved.length} programs';
    if (_options['save'] ?? update case final path?) {
      _writeFile(
          path, [for (final t in all) '${jsonEncode(t.toJson())}\n'].join());
      log('Wrote $path $from');
    }
    if (_outs.isEmpty) return;
    final (:bytes, :time) = unitsOf(_options);
    final tables = [
      for (final t in all) t.inUnits(bytes: bytes, time: time),
    ];
    final environment = measuredOn(tables);
    for (final out in _outs) {
      final format = _options['format'] ?? formatOfPath(out, const {});
      _writeFile(out,
          renderReport(tables, rendererNamed(format, const {}), environment));
      log('Wrote $out $from');
    }
  }
}

/// Writes [text] to the file at [path], creating its folder.
void _writeFile(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

/// Whether [target] compiles a program for the web, which cannot read
/// files or start itself again, so the runner does it for the program.
bool _onWeb(String target) => target == 'js' || target == 'wasm';

/// The `--baseline` of a run, which the runner compares a program on the
/// web with itself (see [runBenchmarks]): the program measures without it
/// and saves its tables, which [compare] takes.
final class _Baseline {
  _Baseline._(this.path, this.threshold, this.tables);

  /// The `--baseline` in [arguments], with its file read now, once for
  /// every program and target: nothing writes the file before the last run
  /// does, since `--save` and `--update` take a single target, and the
  /// runner writes the files of several programs after the last. `null`
  /// without `--baseline`, with `--list`, `--help` or `--version`, which
  /// measure nothing, and when [arguments] are not a program's options,
  /// which the program refuses.
  ///
  /// Throws:
  /// - [FormatException] if an option is invalid, such as `--threshold`,
  ///   which the program does not get, or the file is not a saved run.
  /// - [FileSystemException] if the file cannot be read.
  static _Baseline? of(List<String> arguments) {
    final ParsedArgs options;
    try {
      options =
          parseArgs(arguments, const [...programOptions, ...otherOptions]);
    } on FormatException {
      return null;
    }
    final path = options['baseline'];
    if (path == null || const ['list', 'help', 'version'].any(options.has)) {
      return null;
    }
    checkProgramArgs(options);
    return _Baseline._(path, double.parse(options['threshold'] ?? '5') / 100,
        Comparison.parseAll(File(path).readAsStringSync()));
  }

  /// The file.
  final String path;

  /// The smallest change that counts, as a fraction: 0.05 is 5%.
  final double threshold;

  /// The tables in [path].
  final List<Comparison> tables;

  /// [arguments] for a program on the web that measures for [compare]:
  /// without `--baseline` and `--threshold`, and saving its tables to the
  /// file of `--save`, or else to [save]. Returns them with the file and
  /// the options of [arguments].
  static ({List<String> arguments, String save, ParsedArgs options})
      programArguments(List<String> arguments, String save) {
    final options =
        parseArgs(arguments, const [...programOptions, ...otherOptions]);
    final path = options['save'] ?? save;
    return (
      arguments: [
        ...options.canonical(except: const {'baseline', 'threshold', 'save'}),
        '--save=$path',
        ...options.rest,
      ],
      save: path,
      options: options,
    );
  }

  /// Compares [measured], the tables [program] measured, with those it
  /// measured in [path] (see [isProgramTable]), which may hold the tables
  /// of other programs too, as the program does on a native runtime: shows
  /// how they differ after its report, shown with [options] (see
  /// [baselineComparison]), on [log] or else on standard error, and
  /// returns a message if a cell got slower by more than [threshold], else
  /// `null`.
  String? compare(List<Comparison> measured, String program, ParsedArgs options,
      void Function(String line) log) {
    final titles = {for (final t in measured) t.title};
    final diff = BenchmarkDiff([
      for (final t in tables)
        if (isProgramTable(t, program, titles.contains(t.title))) t,
    ], measured, threshold: threshold);
    final outs = options.all('out');
    final (:text, :aside) = baselineComparison(
        diff,
        path,
        builtInRenderer(options['format'] ??
            (outs.isEmpty ? 'text' : formatOfPath(outs.first, const {}))));
    if (aside) {
      stderr.write(text);
    } else {
      log(text.trimRight());
    }
    return diff.regressions.isEmpty
        ? null
        : 'A cell regressed against --baseline=$path';
  }
}

/// Measures [script] on [target] in one process (see [planRun]), passing it
/// [arguments], and compares its tables with [baseline], when given (see
/// [_Baseline.compare]): it then saves them to the file of `--save`, or
/// else to one in [outputDir]. A program on the web shows its tables as
/// [terminal] says, when given (see [planRun]). A message if a step failed
/// or a cell regressed, else `null`.
Future<String?> _measureOnce(
  String script,
  String target,
  List<String> arguments, {
  required _Baseline? baseline,
  required RichRenderer? terminal,
  required String outputDir,
  required String? commit,
  required String program,
  required Map<String, String> environment,
  required String label,
  required void Function(String line) log,
}) async {
  final run = baseline == null
      ? null
      : _Baseline.programArguments(
          arguments, '$outputDir/${_baseName(script)}.run.jsonl');
  List<Comparison>? measured;
  for (final step in planRun(script, target,
      arguments: run?.arguments ?? arguments,
      outputDir: outputDir,
      commit: commit,
      program: program,
      columns: terminal?.width,
      color: outputTerminal().color)) {
    final failure = await runStep(step,
        environment: environment,
        label: label,
        output: log, onFile: (path, text) {
      if (path == run?.save) measured = Comparison.parseAll(text);
    });
    if (failure != null) return failure;
  }
  if (baseline == null || run == null) return null;
  return baseline.compare(measured ?? const [], program, run.options, log);
}

/// Performs [step] of the run named [label]: a message if it failed, else
/// `null`.
///
/// A command shares this terminal, except one with [RunCommand.files]:
/// [output] gets each line of its standard output but the files it frames,
/// which are written, and then given to [onFile].
///
/// Parameters:
/// - [step]: what to do.
/// - [environment]: variables added to a command's environment.
/// - [label]: the run, for a message.
/// - [output]: where the lines of a [RunCommand.files] command go.
/// - [onFile]: gets the path and text of each file such a command frames.
Future<String?> runStep(
  RunStep step, {
  Map<String, String> environment = const {},
  String label = '',
  required void Function(String line) output,
  void Function(String path, String text)? onFile,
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
            onFile: (path, text) {
              _writeFile(path, text);
              onFile?.call(path, text);
            },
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

/// The options of a run on [target] that the runner measures in several
/// processes and pools, with how many: on `js` and `wasm`, whose programs
/// cannot start themselves again, when [arguments] ask for two or more
/// (see [processesOf]); `null` otherwise, and when [arguments] are invalid
/// or give `--list`, `--help`, `--version` or `--update`, which the program
/// handles, or refuses, in one process.
({ParsedArgs options, int processes})? _pooledRun(
    String target, List<String> arguments) {
  if (!_onWeb(target)) return null;
  try {
    final options =
        parseArgs(arguments, const [...programOptions, ...otherOptions]);
    if (const ['list', 'help', 'version', 'update'].any(options.has)) {
      return null;
    }
    final processes = processesOf(options);
    return processes < 2 ? null : (options: options, processes: processes);
  } on FormatException {
    return null;
  }
}

/// Refuses the [options] of a run the runner pools that its program would
/// refuse, before anything runs, and a `--format` the runner cannot render.
///
/// Throws:
/// - [FormatException] if an option is invalid, or `--format` is not built
///   in.
void _checkPooled(ParsedArgs options) {
  if (options['format'] case final format?) {
    try {
      rendererNamed(format, const {});
    } on FormatException {
      throw FormatException(
          'with several processes on js or wasm, --format takes a built-in '
          'format',
          format);
    }
  }
  checkProgramArgs(options);
}

/// Measures [script] on [target], a web one, in the processes [pooled]
/// asks for: compiles it once as one of them (see [planRun]), runs it in
/// each (see [poolProcesses]) with the display `--progress` asks for,
/// reports their pooled tables (see [reportPooled]), with [terminal] when
/// nothing else picks the format, and compares them with [baseline], when
/// given (see [_Baseline.compare]). A message if a step failed, a cell
/// regressed or `--fail-on-warning` found a warning, else `null`.
Future<String?> _measurePooled(
  String script,
  String target,
  ({ParsedArgs options, int processes}) pooled, {
  required _Baseline? baseline,
  required RichRenderer? terminal,
  required String outputDir,
  required String? commit,
  required String program,
  required Map<String, String> environment,
  required String label,
  required void Function(String line) log,
}) async {
  final (:options, :processes) = pooled;
  // Only a frame of the output: the runner keeps the text.
  final save = '$outputDir/${_baseName(script)}.process.jsonl';
  final steps = planRun(script, target,
      arguments: otherProcessArgs(options, save: save),
      outputDir: outputDir,
      commit: commit,
      program: program,
      share: processes);
  for (final step in steps.take(steps.length - 1)) {
    final failure = await runStep(step,
        environment: environment, label: label, output: log);
    if (failure != null) return failure;
  }
  final progress = await pooledProgress(options, processes);
  final (:runs, :failure) = await poolProcesses(
      steps.last as RunCommand, processes,
      environment: environment, label: label, progress: progress);
  await progress?.finish(summary: failure == null);
  if (failure != null) return failure;
  final tables = poolRuns(runs);
  final warned = reportPooled(tables, options, log, terminal: terminal);
  return baseline?.compare(tables, program, options, log) ?? warned;
}

/// Runs [node], a program compiled for the web as one of [processes]
/// processes that measure together (see [planRun]), that many times, one
/// after another, and returns the tables each saved, framed, to the file
/// of its [RunCommand.files]; [progress] shows how they are doing, from the
/// progress lines each prints. The rest of what they print is left out. A
/// process that fails stops the run, with a message that ends with what it
/// wrote to standard error.
///
/// Parameters:
/// - [environment]: variables added to each process's environment.
/// - [label]: the run, for a message.
Future<({List<List<Comparison>> runs, String? failure})> poolProcesses(
  RunCommand node,
  int processes, {
  Map<String, String> environment = const {},
  String label = '',
  Progress? progress,
}) async {
  final runs = <List<Comparison>>[];
  final ticker = progress == null
      ? null
      : Timer.periodic(
          const Duration(milliseconds: 250), (_) => progress.tick());
  try {
    for (var i = 1; i <= processes; i++) {
      progress?.startProcess(i);
      var saved = '';
      final failure = await _runProcess(node, environment, label,
          onSaved: (text) => saved = text, onProgress: progress?.childLine);
      if (failure != null) return (runs: runs, failure: failure);
      final tables = Comparison.parseAll(saved);
      progress?.endProcess(cellCount(tables));
      runs.add(tables);
    }
  } finally {
    ticker?.cancel();
  }
  return (runs: runs, failure: null);
}

/// Runs [node], one process of [poolProcesses]: [onSaved] gets the text of
/// the file it frames, [onProgress] each progress line it prints, without
/// [childLinePrefix]. A message if it failed, with its standard error, else
/// `null`.
Future<String?> _runProcess(
  RunCommand node,
  Map<String, String> environment,
  String label, {
  required void Function(String text) onSaved,
  void Function(String json)? onProgress,
}) async {
  try {
    final process = await Process.start(node.executable, node.arguments,
        environment: environment);
    final errors = StringBuffer();
    final reader = FrameReader(
      node.files ?? const {},
      onLine: (line) {
        if (line.startsWith(childLinePrefix)) {
          onProgress?.call(line.substring(childLinePrefix.length));
        }
      },
      onFile: (_, text) => onSaved(text),
    );
    await Future.wait([
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach(reader.add),
      process.stderr.transform(utf8.decoder).forEach(errors.write),
    ]);
    reader.close();
    final code = await process.exitCode;
    if (code == 0) return null;
    return [
      'Failed with exit code $code: $node',
      if (errors.isNotEmpty) '$errors'.trimRight(),
    ].join('\n');
  } on ProcessException catch (error) {
    return 'Failed to start $node for $label: ${error.message}';
  }
}

/// Reports [tables], pooled from the processes of a program on the web
/// (see [poolProcesses]), as the program reports its tables with
/// `--processes` on the VM, for the options in [options]: on [log] in the
/// format `--format` or the first `--out` names, else with [terminal], the
/// renderer of a terminal that shows ANSI escapes (see
/// [terminalRenderer]), else text; to the file of `--save`; and to each
/// `--out`, in the format `--format` or its extension names. Each report
/// ends with the notes and the machine. A message when `--fail-on-warning`
/// finds a warning, else `null`.
String? reportPooled(
  List<Comparison> tables,
  ParsedArgs options,
  void Function(String line) log, {
  RichRenderer? terminal,
}) {
  final (:bytes, :time) = unitsOf(options);
  final shown = [
    for (final t in tables) t.inUnits(bytes: bytes, time: time),
  ];
  final environment = measuredOn(shown);
  final outs = options.all('out');
  String report(String? path) => renderReport(
      shown,
      switch ((options['format'], path)) {
        (final format?, _) => rendererNamed(format, const {}),
        (null, final path?) =>
          rendererNamed(formatOfPath(path, const {}), const {}),
        (null, null) => terminal ?? const TextRenderer(),
      },
      environment);
  final text = report(outs.isEmpty ? null : outs.first).trimRight();
  if (text.isNotEmpty) log(text);
  if (options['save'] case final path?) {
    _writeFile(
        path, [for (final t in tables) '${jsonEncode(t.toJson())}\n'].join());
  }
  for (final out in outs) {
    _writeFile(out, report(out));
  }
  return options.has('fail-on-warning') &&
          tables.any((t) => t.warnings.isNotEmpty)
      ? 'A table has a warning, and --fail-on-warning was given'
      : null;
}
