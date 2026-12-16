// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../progress.dart';
import '../statistic.dart';

import '../cli/report_file.dart';

/// `aot` in a compiled executable, `jit` otherwise. Flutter's profile mode
/// compiles ahead of time but sets `dart.vm.profile`, not `dart.vm.product`.
String runtimeName() => const bool.fromEnvironment('dart.vm.product') ||
        const bool.fromEnvironment('dart.vm.profile')
    ? 'aot'
    : 'jit';

/// The Dart version, operating system and logical processor count.
Map<String, String> describe() => {
      'dart': Platform.version.split(' ').first,
      'os': Platform.operatingSystem,
      'cpus': '${Platform.numberOfProcessors}',
    };

/// One line describing where the benchmarks ran: [describeEnvironment].
String? environmentLine() => describeEnvironment();

/// The environment variable [name].
String? environmentVariable(String name) => Platform.environment[name];

/// The `MICROBENCH_ARGS` environment variable.
String? environmentArgs() => Platform.environment['MICROBENCH_ARGS'];

/// The environment variable that gives a process of another's
/// `--processes` its share of the measurement: how many processes measure
/// together.
const processShareVariable = 'MICROBENCH_PROCESS_SHARE';

/// The [processShareVariable] environment variable.
String? processShare() => Platform.environment[processShareVariable];

/// Standard output.
StringSink standardOutput() => stdout;

/// Standard error.
StringSink standardError() => stderr;

/// The most memory this process has held, in bytes.
int? peakMemory() => ProcessInfo.maxRss;

/// Whether files can be read: yes with `dart:io`.
bool readsFiles() => true;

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
/// It measures its [share] of each measurement, which it reads from
/// [processShareVariable]. Its standard output is discarded. [command]
/// replaces [selfCommand], for tests.
///
/// With [onProgress], the process reports its progress (see
/// `ProgressMode.child`), and [onProgress] gets each state line.
///
/// Throws:
/// - [StateError] if the process fails, with its standard error.
Future<String> runAgain(
  List<String> args, {
  required int share,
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
        processShareVariable: '$share',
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

/// Where standard output goes, for choosing how tables look.
({
  bool terminal,
  bool ansi,
  int columns,
  String? term,
  bool ci,
  bool color,
}) outputTerminal() {
  final env = Platform.environment;
  final terminal = stdout.hasTerminal;
  return (
    terminal: terminal,
    ansi: stdout.supportsAnsiEscapes,
    // Tests never run on a terminal.
    columns: terminal ? stdout.terminalColumns : 80, // coverage:ignore-line
    term: env['TERM'],
    ci: !const {null, '', 'false'}.contains(env['CI']),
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

/// A [Progress] drawn by a [ProgressReporter] in another isolate, on
/// standard error, which also writes the console text to standard output.
/// A synchronous benchmark holds this isolate while one call runs; the
/// other keeps redrawing, so the elapsed time keeps moving.
///
/// Parameters:
/// - [mode]: [ProgressMode.rich].
/// - [label], [processes]: the run, for [ProgressState].
/// - [statistic]: how samples become the time per run shown.
/// - [columns], [lines], [color]: the terminal.
Future<Progress> progressElsewhere({
  required ProgressMode mode,
  required String label,
  required int processes,
  required Statistic statistic,
  required int columns,
  required int lines,
  required bool color,
}) async {
  final ready = ReceivePort();
  await Isolate.spawn(_drawProgress, (
    ready.sendPort,
    mode.index,
    label,
    processes,
    statistic.index,
    columns,
    lines,
    color,
  ));
  final port = await ready.first as SendPort;
  return ProgressMessages(port.send, (summary) async {
    final done = ReceivePort();
    port.send(['finish', summary, done.sendPort]);
    await done.first;
  });
}

/// The size of the terminal standard error shows now, so the progress panel
/// follows it as it is resized; `null` without one.
({int columns, int lines})? _stderrSize() {
  if (!stderr.hasTerminal) return null;
  // coverage:ignore-start
  // Tests never run on a terminal.
  try {
    return (columns: stderr.terminalColumns, lines: stderr.terminalLines);
  } on StdoutException {
    return null;
  }
  // coverage:ignore-end
}

/// The other isolate of [progressElsewhere]: draws until told to finish.
void _drawProgress(
  (SendPort, int, String, int, int, int, int, bool) setup,
) {
  final (ready, mode, label, processes, statistic, columns, lines, color) =
      setup;
  final reporter = ProgressReporter(
    mode: ProgressMode.values[mode],
    out: stderr,
    console: stdout,
    state: ProgressState(label, processes),
    statistic: Statistic.values[statistic],
    clock: progressClock(),
    columns: columns,
    lines: lines,
    size: _stderrSize,
    color: color,
  );
  final port = ReceivePort();
  final ticker =
      Timer.periodic(const Duration(milliseconds: 250), (_) => reporter.tick());
  port.listen((message) async {
    if (message case ['finish', final bool summary, final SendPort done]) {
      ticker.cancel();
      port.close();
      await reporter.finish(summary: summary);
      await stdout.flush();
      done.send(null);
      return;
    }
    applyProgressMessage(reporter, message as List<Object?>);
  });
  ready.send(port.sendPort);
}
