// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

/// A [StringSink] that writes to a file, and optionally echoes to stdout.
///
/// Every write goes to disk at once, so a long benchmark run that is
/// interrupted keeps everything written so far. Pass one as the `out` of
/// `runComparison` to stream tables into a report.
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
/// Dart version, operating system and processor count. Benchmark numbers
/// mean little without it.
String environmentSummary() {
  return 'Dart ${Platform.version}; ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion}; '
      '${Platform.numberOfProcessors} logical processors';
}
