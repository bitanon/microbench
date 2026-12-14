// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import '../environment.dart' show detectRuntime;

/// A [StringSink] that writes to a file, and optionally echoes to stdout.
///
/// Every write goes to disk at once, so a long benchmark run that is
/// interrupted keeps everything written so far. Pass one as the `out` of
/// `compareTable` to stream tables into a report.
///
/// {@category Reporting}
final class ReportFile implements StringSink {
  /// Creates or truncates the file at [path].
  ///
  /// Parameters:
  /// - [path]: the file to write; parent folders are created.
  /// - [echo]: whether to also write everything to stdout.
  ///
  /// Throws:
  /// - [FileSystemException] if the file cannot be opened.
  factory ReportFile(String path, {bool echo = true}) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    return ReportFile._(file.openSync(mode: FileMode.writeOnly), echo);
  }

  ReportFile._(this._file, this.echo);

  final RandomAccessFile _file;

  /// Whether writes are echoed to stdout.
  final bool echo;

  @override
  void write(Object? object) {
    final text = '$object';
    _file.writeStringSync(text);
    if (echo) stdout.write(text);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    write(objects.join(separator));
  }

  @override
  void writeCharCode(int charCode) {
    write(String.fromCharCode(charCode));
  }

  @override
  void writeln([Object? object = '']) {
    write('$object\n');
  }

  /// Closes the file. Further writes throw.
  void close() => _file.closeSync();
}

/// One line describing where the benchmarks ran, for a report's footer: the
/// number of logical processors, the operating system, and the Dart version
/// and runtime (`AOT`, `JIT`). Benchmark numbers mean little without it.
///
/// ```text
/// 16 logical processors; windows "Windows 10 Pro" 10.0 (Build 19045);
/// Dart 3.10.4 (stable) (...) on "windows_x64", AOT
/// ```
///
/// It does not name the processor's model, which only a command such as
/// `lscpu` reports: running a command from a benchmark program can slow
/// down the code it measures. Name the machine in the report's own text
/// when it matters.
///
/// {@category Reporting}
String describeEnvironment() =>
    '${Platform.numberOfProcessors} logical processors; '
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}; '
    'Dart ${Platform.version}, ${detectRuntime().toUpperCase()}';
