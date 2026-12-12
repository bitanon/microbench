// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:test/test.dart';

import 'io_utils.dart';

void main() {
  final temp = tempDirPerTest();

  group('ReportFile', () {
    test('writes every StringSink call, creating folders', () {
      final path = pathIn(temp(), 'a/b/report.md');
      final file = ReportFile(path, echo: false);
      file
        ..write('x')
        ..writeln('y')
        ..writeln()
        ..writeAll([1, 2, 3], ',')
        ..writeCharCode(0x21);
      expect(file.echo, isFalse);
      file.close();
      expect(File(path).readAsStringSync(), 'xy\n\n1,2,3!');
    });

    test('truncates an existing file, and echoes by default', () {
      final path = writeIn(temp(), 'r.md', 'old content');
      final file = ReportFile(path);
      expect(file.echo, isTrue);
      file.write('');
      file.close();
      expect(File(path).readAsStringSync(), '');
    });
  });

  group('environmentSummary', () {
    test('names the processor count, OS, Dart version and runtime', () {
      expect(
          environmentSummary(),
          '${Platform.numberOfProcessors} logical processors; '
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion}; '
          'Dart ${Platform.version}, JIT');
    });

    // The SDK decodes the output of Process.runSync with an untyped call to
    // `decode`, so in a program that can reach it, the AOT compiler assumes
    // that every `decode` method takes any argument. A decoder that
    // inherits Codec.decode then reads its input through virtual calls:
    // Base-16 decoding measured 2-3x slower in a benchmark program that
    // named the processor this way.
    test('no file of lib/ calls Process.runSync', () {
      final calls = [
        for (final file in Directory('lib').listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              file.readAsStringSync().contains('Process.runSync'))
            file.path,
      ];
      expect(calls, isEmpty);
    });
  });
}
