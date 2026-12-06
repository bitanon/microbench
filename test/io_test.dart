// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:microbench/src/platform/platform_io.dart' as io;
import 'package:microbench/src/progress.dart' show ProgressMode;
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

  test('progress platform', () async {
    final t = io.progressTerminal();
    expect(t.web, isFalse);
    expect(t.columns, greaterThan(0));
    expect(t.lines, greaterThan(0));
    expect(io.isProgressChild(), isFalse);
    expect(io.progressSink(), same(stderr));
    final clock = io.progressClock();
    final before = clock();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(clock(), greaterThan(before));

    var ticks = 0;
    final stop = io.everyQuarterSecond(() => ticks++);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    stop();
    final seen = ticks;
    expect(seen, greaterThanOrEqualTo(1));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(ticks, seen);
  });

  test('progress drawn in another isolate starts and finishes', () async {
    final p = await io.progressElsewhere(
      mode: ProgressMode.line,
      label: 'test',
      processes: 1,
      statistic: Statistic.median,
      columns: 80,
      lines: 24,
      color: false,
    );
    expect(p.drawsElsewhere, isTrue);
    p
      ..startProcess(1)
      ..cellsStarting('T', 'g', 'c', ['a'])
      ..measuring(['a'])
      ..opening(0);
    // Hold this isolate, as a long synchronous run does; the other one
    // keeps drawing meanwhile.
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < 300) {}
    await p.finish(summary: false);
  });

  test('environmentSummary', () {
    final summary = environmentSummary();
    expect(summary, startsWith('Dart '));
    expect(summary, contains('${Platform.numberOfProcessors} logical'));
  });
}
