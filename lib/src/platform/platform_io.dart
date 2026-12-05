// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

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
