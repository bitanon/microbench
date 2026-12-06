// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../progress.dart' show childLinePrefix;

import '../cli/report_file.dart';

/// `aot` in a compiled executable, `jit` otherwise.
String runtimeName() =>
    const bool.fromEnvironment('dart.vm.product') ? 'aot' : 'jit';

/// The Dart version, operating system and logical processor count.
Map<String, String> describe() => {
      'dart': Platform.version.split(' ').first,
      'os': Platform.operatingSystem,
      'cpus': '${Platform.numberOfProcessors}',
    };

/// The `MICROBENCH_ARGS` environment variable.
String? environmentArgs() => Platform.environment['MICROBENCH_ARGS'];

/// Standard output.
StringSink standardOutput() => stdout;

/// A sink writing to the file at [path], which [closeOutput] closes.
///
/// Parameters:
/// - [path]: the file to create or truncate.
/// - [echo]: whether to also write to standard output.
StringSink openOutput(String path, {bool echo = false}) =>
    ReportFile(path, echo: echo);

/// Closes a sink from [openOutput].
void closeOutput(StringSink sink) => (sink as ReportFile).close();

/// The text of the file at [path].
String readText(String path) => File(path).readAsStringSync();

/// Writes [text] to the file at [path].
void writeText(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

/// Sets the process exit code.
void setExitCode(int code) => exitCode = code;

/// Whether [runAgain] can start this program again: yes on the VM.
bool canRunAgain() => true;

/// The command that starts this program again: a compiled program is its
/// own executable; otherwise the VM runs the script again with the same VM
/// options.
({String executable, List<String> prefix}) selfCommand() => (
      executable: Platform.resolvedExecutable,
      prefix: runtimeName() == 'aot'
          ? const <String>[]
          : [...Platform.executableArguments, Platform.script.toFilePath()],
    );

/// Runs this program again in a new process with [args], both on its
/// command line and in `MICROBENCH_ARGS` (for a plain `main`), plus a
/// `--save` to a temporary file; waits for it and returns the file's text.
/// Its standard output is discarded. [command] replaces [selfCommand], for
/// tests.
///
/// With [onProgress], the process reports its progress (see
/// `ProgressMode.child`), and [onProgress] gets each state line.
///
/// Throws:
/// - [StateError] if the process fails, with its standard error.
Future<String> runAgain(
  List<String> args, {
  void Function(String json)? onProgress,
  ({String executable, List<String> prefix})? command,
}) async {
  final dir = Directory.systemTemp.createTempSync('microbench');
  try {
    final save = '${dir.path}${Platform.pathSeparator}results.jsonl';
    // Before any `--`, after which the program's own arguments start.
    final end = args.indexOf('--');
    final all = [...args]..insert(end < 0 ? args.length : end, '--save=$save');
    // Without [command] only in a real run, which the --processes tests
    // start as separate processes, out of reach of in-process coverage.
    final self = command ?? selfCommand(); // coverage:ignore-line
    final process = await Process.start(
      self.executable,
      [...self.prefix, ...all],
      environment: {
        'MICROBENCH_ARGS': jsonEncode(all),
        if (onProgress != null) childProgressVariable: '1',
      },
    );
    final errors = StringBuffer();
    final drained = process.stdout.drain<void>();
    await process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
      if (line.startsWith(childLinePrefix)) {
        onProgress?.call(line.substring(childLinePrefix.length));
      } else {
        errors.writeln(line);
      }
    });
    await drained;
    final code = await process.exitCode;
    if (code != 0) {
      throw StateError('a process of --processes failed with exit code '
          '$code: $errors');
    }
    return File(save).readAsStringSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// The environment variable that makes a process of `--processes` report
/// its progress to its parent.
const childProgressVariable = 'MICROBENCH_PROGRESS';

/// Whether this process reports its progress to a parent (see [runAgain]).
bool isProgressChild() => Platform.environment[childProgressVariable] == '1';

/// Where progress goes: standard error.
StringSink progressSink() => stderr;

/// Where standard error goes, for choosing how to show progress.
({
  bool web,
  bool terminal,
  bool ansi,
  int columns,
  int lines,
  String? term,
  bool ci,
  bool color,
}) progressTerminal() {
  final env = Platform.environment;
  final terminal = stderr.hasTerminal;
  final isCi = !const {null, '', 'false'}.contains(env['CI']);
  return (
    web: false,
    terminal: terminal,
    ansi: stderr.supportsAnsiEscapes,
    // coverage:ignore-start
    // Tests never run on a terminal.
    columns: terminal ? stderr.terminalColumns : 80,
    lines: terminal ? stderr.terminalLines : 24,
    // coverage:ignore-end
    term: env['TERM'],
    ci: isCi,
    color: (env['NO_COLOR'] ?? '').isEmpty,
  );
}

/// The microseconds since some fixed moment.
int Function() progressClock() {
  final watch = Stopwatch()..start();
  return () => watch.elapsedMicroseconds;
}

/// Calls [tick] every 250 ms until the returned function is called.
void Function() everyQuarterSecond(void Function() tick) =>
    Timer.periodic(const Duration(milliseconds: 250), (_) => tick()).cancel;
