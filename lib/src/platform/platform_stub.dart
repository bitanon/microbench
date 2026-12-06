// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// `js` under dart2js, where every number is a JavaScript double; `wasm`
/// otherwise.
String runtimeName() => identical(0, 0.0) ? 'js' : 'wasm';

/// Nothing is known without `dart:io`.
Map<String, String> describe() => const {};

/// No environment variables on the web.
String? environmentArgs() => null;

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
Future<String> runAgain(List<String> args) => _noFiles();

/// Prints [line] with [print]: there is no standard error on the web.
void progress(String line) => print(line);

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
