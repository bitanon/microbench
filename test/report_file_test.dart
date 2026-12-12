// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:microbench/src/cli/machine.dart';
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
    test('names the processor, operating system, Dart version and runtime', () {
      expect(
          environmentSummary(),
          '$processorName, ${Platform.numberOfProcessors} logical processors; '
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion}; '
          'Dart ${Platform.version}, JIT');
    });
  });
}
