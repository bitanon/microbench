// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import '../frames.dart';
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
String? environmentVariable(String name) => null;

/// No environment variables on the web.
String? environmentArgs() => null;

/// Never set: no process starts this one on the web.
String? processShare() => null;

/// Standard output, through [print].
StringSink standardOutput() => _PrintSink();

/// Through [print], since there is no standard error.
StringSink standardError() => _PrintSink();

Never _noFiles() => throw UnsupportedError('Files need dart:io');

/// Unknown without `dart:io`.
int? peakMemory() => null;

/// Whether files can be read: not without `dart:io`.
bool readsFiles() => false;

/// A sink for the file at [path], which the `microbench` runner writes:
/// [closeOutput] prints its text framed for the runner (see [frame]).
///
/// Parameters:
/// - [path]: the file the runner writes.
/// - [echo]: whether to also print the text as it comes.
StringSink openOutput(String path, {bool echo = false}) =>
    _FramedFile(path, echo ? _PrintSink() : null);

/// Prints the text of a sink from [openOutput], framed for the runner.
void closeOutput(StringSink sink) => (sink as _FramedFile).close();

/// Unsupported without `dart:io`.
String readText(String path) => _noFiles();

/// Prints [text] framed for the `microbench` runner, which writes it to the
/// file at [path] (see [frame]). Run some other way, the frame is printed
/// with the rest of the output.
void writeText(String path, String text) => frame(path, text).forEach(print);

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

/// The width of the terminal the `microbench` runner shows this program's
/// output on, when it shows rich tables; 0 otherwise.
const _definedColumns = int.fromEnvironment('microbench.columns');

/// Whether the `microbench` runner allows colors, as `NO_COLOR` says.
const _definedColor =
    bool.fromEnvironment('microbench.color', defaultValue: true);

/// Where the `microbench` runner shows what this program prints, as it
/// tells it in the `microbench.columns` and `microbench.color` defines:
/// a terminal of that many columns that shows ANSI escapes; otherwise none.
({
  bool terminal,
  bool ansi,
  int columns,
  String? term,
  bool ci,
  bool color,
}) outputTerminal() => (
      terminal: _definedColumns > 0,
      ansi: true,
      columns: _definedColumns,
      term: null,
      ci: false,
      color: _definedColor,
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

/// The text of a file, printed framed for the runner when closed, and as it
/// comes to [_echo] when there is one.
final class _FramedFile implements StringSink {
  _FramedFile(this._path, this._echo);

  final String _path;
  final _PrintSink? _echo;
  final _text = StringBuffer();

  @override
  void write(Object? object) {
    final text = '$object';
    _text.write(text);
    _echo?.write(text);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => write('$object\n');

  /// Prints what [_echo] holds of an unfinished line, then the frame.
  void close() {
    _echo?.flush();
    writeText(_path, _text.toString());
  }
}

/// Prints each complete line with [print].
class _PrintSink implements StringSink {
  final _buffer = StringBuffer();

  /// Prints the unfinished line, if any.
  void flush() {
    if (_buffer.isEmpty) return;
    print(_buffer);
    _buffer.clear();
  }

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
