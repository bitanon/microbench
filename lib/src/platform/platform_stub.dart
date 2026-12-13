// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import '../progress.dart';
import '../statistic.dart';

/// `js` under dart2js, where every number is a JavaScript double; `wasm`
/// otherwise.
String runtimeName() => identical(0, 0.0) ? 'js' : 'wasm';

/// Nothing is known without `dart:io`.
Map<String, String> describe() => const {};

/// Nothing describes the machine without `dart:io`.
String? environmentLine() => null;

/// No environment variables on the web.
String? environmentArgs() => null;

/// Never set: no process starts this one on the web.
String? processShare() => null;

/// Standard output, through [print].
StringSink standardOutput() => _PrintSink();

Never _noFiles() => throw UnsupportedError(
    'Files need dart:io; on the web, redirect the output instead');

/// Unsupported without `dart:io`.
StringSink openOutput(String path, {bool echo = false}) => _noFiles();

/// Unsupported without `dart:io`.
void closeOutput(StringSink sink) => _noFiles();

/// Unsupported without `dart:io`.
String readText(String path) => _noFiles();

/// Unsupported without `dart:io`.
void writeText(String path, String text) => _noFiles();

/// Does nothing: there is no exit code without `dart:io`.
void setExitCode(int code) {}

/// Whether [runAgain] can start this program again: not on the web.
bool canRunAgain() => false;

/// Unsupported without `dart:io`.
Future<String> runAgain(
  List<String> args, {
  required int share,
  void Function(String json)? onProgress,
}) =>
    _noFiles();

/// Never: no process starts this one on the web.
bool isProgressChild() => false;

/// Where progress goes: [print], since there is no standard error.
StringSink progressSink() => _PrintSink();

/// The web: no terminal.
({
  bool web,
  bool terminal,
  bool ansi,
  int columns,
  int lines,
  String? term,
  bool ci,
  bool color,
}) progressTerminal() => (
      web: true,
      terminal: false,
      ansi: false,
      columns: 80,
      lines: 24,
      term: null,
      ci: false,
      color: false,
    );

/// The microseconds since some fixed moment.
int Function() progressClock() {
  final watch = Stopwatch()..start();
  return () => watch.elapsedMicroseconds;
}

/// Unsupported: on the web, progress is off.
Future<Progress> progressElsewhere({
  required ProgressMode mode,
  required String label,
  required int processes,
  required Statistic statistic,
  required int columns,
  required int lines,
  required bool color,
}) =>
    throw UnsupportedError('progress in another isolate');

/// Calls [tick] every 250 ms until the returned function is called.
void Function() everyQuarterSecond(void Function() tick) =>
    Timer.periodic(const Duration(milliseconds: 250), (_) => tick()).cancel;

/// Prints each complete line with [print].
class _PrintSink implements StringSink {
  final _buffer = StringBuffer();

  @override
  void write(Object? object) {
    _buffer.write(object);
    final text = _buffer.toString();
    final end = text.lastIndexOf('\n');
    if (end < 0) return;
    for (final line in text.substring(0, end).split('\n')) {
      print(line);
    }
    _buffer
      ..clear()
      ..write(text.substring(end + 1));
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => write('$object\n');
}
