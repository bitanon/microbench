// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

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
/// Its output is discarded. [command] replaces [selfCommand], for tests.
///
/// Throws:
/// - [StateError] if the process fails, with its standard error.
Future<String> runAgain(
  List<String> args, {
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
    final result = await Process.run(
      self.executable,
      [...self.prefix, ...all],
      environment: {'MICROBENCH_ARGS': jsonEncode(all)},
    );
    if (result.exitCode != 0) {
      throw StateError('a process of --processes failed with exit code '
          '${result.exitCode}: ${result.stderr}');
    }
    return File(save).readAsStringSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Writes [line] to standard error, apart from the tables.
void progress(String line) => stderr.writeln(line);
