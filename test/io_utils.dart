// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// VM-only helpers: temporary folders and the scripts tests run as other
// processes.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

/// A fresh system temporary folder for each test, deleted after it.
/// Returns a getter, since the folder changes per test.
Directory Function() tempDirPerTest() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('microbench_'));
  tearDown(() {
    exitCode = 0;
    temp.deleteSync(recursive: true);
  });
  return () => temp;
}

/// A fresh folder under `build/` for each test, so that scripts written
/// there resolve `package:microbench`. Returns a getter.
Directory Function() buildDirPerTest(String prefix) {
  late Directory dir;
  setUp(() => dir = (Directory('build')..createSync()).createTempSync(prefix));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // build/ is ignored by git; a locked file can stay.
    }
  });
  return () => dir;
}

/// [name] (with `/` separators) under [dir], in the platform's form.
String pathIn(Directory dir, String name) =>
    [dir.path, ...name.split('/')].join(Platform.pathSeparator);

/// Writes [text] to [name] under [dir], creating folders, and returns the
/// path.
String writeIn(Directory dir, String name, String text) {
  final path = pathIn(dir, name);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  return path;
}

/// What [body] writes to standard output.
Future<String> standardOutputOf(FutureOr<void> Function() body) async {
  final out = _Capture();
  await IOOverrides.runZoned(() async => body(), stdout: () => out);
  return out.text.toString();
}

/// What [body] writes to standard output and to standard error.
Future<({String out, String error})> outputOf(
    FutureOr<void> Function() body) async {
  final out = _Capture();
  final error = _Capture();
  await IOOverrides.runZoned(() async => body(),
      stdout: () => out, stderr: () => error);
  return (out: '${out.text}', error: '${error.text}');
}

/// A standard output that keeps what is written and is not a terminal.
class _Capture implements Stdout {
  final text = StringBuffer();

  @override
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  void write(Object? object) => text.write(object);

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.transform(utf8.decoder).forEach(text.write);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The only cell of the only table saved at [path].
Measurement savedCell(String path) =>
    Comparison.parseAll(File(path).readAsStringSync())
        .single
        .suites
        .single
        .rows
        .single
        .cells
        .single!;

/// A program that exits with 0 when its arguments are exactly `-- x`, else 5.
const okScript = '''
import 'dart:io';
void main(List<String> args) {
  exitCode = args.join(' ') == '-- x' ? 0 : 5;
}
''';
