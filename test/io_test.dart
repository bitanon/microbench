// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('microbench_'));
  tearDown(() => temp.deleteSync(recursive: true));

  String path(String name) => '${temp.path}${Platform.pathSeparator}$name';

  group('ReportFile', () {
    test('writes every StringSink call, creating folders', () {
      final file = ReportFile(path('a/b/report.md'), echo: false);
      file
        ..write('x')
        ..writeln('y')
        ..writeln()
        ..writeAll([1, 2, 3], ',')
        ..writeCharCode(0x21);
      expect(file.echo, isFalse);
      file.close();
      expect(File(path('a/b/report.md')).readAsStringSync(), 'xy\n\n1,2,3!');
    });

    test('truncates an existing file and echoes', () {
      File(path('r.md')).writeAsStringSync('old content');
      final file = ReportFile(path('r.md'));
      file.write('');
      file.close();
      expect(File(path('r.md')).readAsStringSync(), '');
    });
  });

  test('environmentSummary', () {
    final summary = environmentSummary();
    expect(summary, startsWith('Dart '));
    expect(summary, contains('${Platform.numberOfProcessors} logical'));
  });
}
