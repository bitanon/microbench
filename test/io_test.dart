// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart';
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

  group('embedFile', () {
    late String source, target;
    setUp(() {
      source = path('BENCH.md');
      target = path('README.md');
      File(source).writeAsStringSync('new 1\nnew 2\n');
    });

    test('replaces the content between default markers', () {
      File(target).writeAsStringSync(
        'intro\n<!-- file: $source -->\nold\n<!-- end $source -->\noutro\n',
      );
      expect(embedFile(source: source, target: target), isTrue);
      expect(
        File(target).readAsStringSync(),
        'intro\n<!-- file: $source -->\nnew 1\nnew 2\n'
        '<!-- end $source -->\noutro\n',
      );
    });

    test('keeps CRLF and matches indented markers', () {
      File(target).writeAsStringSync('a\r\n  <s>\r\nold\r\n<e>  \r\nb');
      embedFile(
        source: source,
        target: target,
        startMarker: '<s>',
        endMarker: '<e>',
      );
      expect(
        File(target).readAsStringSync(),
        'a\r\n  <s>\r\nnew 1\r\nnew 2\r\n<e>  \r\nb',
      );
    });

    test('does not rewrite an up-to-date file', () {
      File(target).writeAsStringSync('<s>\nnew 1\nnew 2\n<e>');
      final before = File(target).lastModifiedSync();
      expect(
        embedFile(
          source: source,
          target: target,
          startMarker: '<s>',
          endMarker: '<e>',
        ),
        isFalse,
      );
      expect(File(target).lastModifiedSync(), before);
    });

    test('missing markers throw FormatException', () {
      File(target).writeAsStringSync('no markers');
      expect(
        () => embedFile(source: source, target: target),
        throwsFormatException,
      );
      File(target).writeAsStringSync('<s>\nunclosed');
      expect(
        () => embedFile(source: source, target: target, startMarker: '<s>'),
        throwsFormatException,
      );
    });

    test('missing files throw FileSystemException', () {
      expect(
        () => embedFile(source: path('none.md'), target: target),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('compileAndRun', () {
    test('returns the program exit code', () async {
      final script = path('prog.dart');
      File(script).writeAsStringSync(
        'import "dart:io";\nvoid main(List<String> a) => exit(a.length);\n',
      );
      final code = await compileAndRun(
        script,
        arguments: ['x', 'y', 'z'],
        outputDir: path('out'),
      );
      expect(code, 3);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('returns the compiler exit code on errors', () async {
      final script = path('bad');
      File(script).writeAsStringSync('void main() { nope }');
      final code = await compileAndRun(script, outputDir: path('out'));
      expect(code, isNot(0));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  test('environmentSummary', () {
    final summary = environmentSummary();
    expect(summary, startsWith('Dart '));
    expect(summary, contains('${Platform.numberOfProcessors} logical'));
  });
}
