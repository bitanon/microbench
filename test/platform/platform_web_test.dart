// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The web platform layer (lib/src/platform/platform_stub.dart), on node and
// wasm. Its native twin is covered in platform_io_test.dart.

@TestOn('!vm')
library;

import 'dart:async';

import 'package:microbench/microbench.dart';
import 'package:microbench/src/environment.dart';
import 'package:microbench/src/frames.dart';
import 'package:microbench/src/platform/platform_stub.dart' as stub;
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

import '../utils.dart';

/// Runs [body], returning what it printed.
Future<List<String>> printed(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, __, ___, line) => lines.add(line),
    ),
  );
  return lines;
}

void main() {
  group('environment', () {
    test('the runtime is js or wasm', () {
      expect(detectRuntime(), isIn(['js', 'wasm']));
      expect(currentEnvironment()['runtime'], detectRuntime());
    });

    test('the version, asserts and the timer are known', () {
      final environment = currentEnvironment();
      expect(environment['microbench'], packageVersion);
      expect(environment['asserts'], isIn(['on', 'off']));
      expect(environment['timer'], matches(RegExp(r'^[1-9][0-9]* ns$')));
    });

    test('no peak memory, and no environment variables', () {
      expect(stub.peakMemory(), isNull);
      expect(stub.environmentVariable('PATH'), isNull);
      expect(currentEnvironment(), isNot(contains('commit')));
    });

    test('no terminal unless the runner names one', () {
      final t = stub.outputTerminal();
      expect(t.terminal, isFalse);
      expect(t.columns, 0);
      expect(t.color, isTrue);
    });

    test('no standard error: its lines are printed', () async {
      expect(await printed(() async => stub.standardError().write('a\nb\n')),
          ['a', 'b']);
    });
  });

  group('trailer', () {
    test('nothing names the machine on the web', () async {
      final out = StringBuffer();
      await RunSettings(out: out).apply(() => microbench(
            ['--format=md'],
            () => closures('t', {'a': () => 1}, options: MeasureOptions.quick),
          ));
      expect(out.toString(), contains('| t | a |'));
      expect(out.toString(), isNot(contains('Measured on')));
    });
  });

  group('files', () {
    test('cannot be read', () {
      expect(stub.readsFiles(), isFalse);
      expect(() => stub.readText('a.jsonl'), throwsUnsupportedError);
    });

    test('are printed framed for the runner', () async {
      expect(await printed(() async => stub.writeText('a.md', 'x\ny\n')),
          frame('a.md', 'x\ny\n'));
      final lines = await printed(() async {
        final quiet = stub.openOutput('quiet.md')..write('a\nb');
        final echoed = stub.openOutput('echoed.md', echo: true)
          ..writeln('c')
          ..write('d');
        print('-');
        stub.closeOutput(quiet);
        stub.closeOutput(echoed);
      });
      expect(lines, [
        'c',
        '-',
        ...frame('quiet.md', 'a\nb'),
        'd',
        ...frame('echoed.md', 'c\nd'),
      ]);
    });

    test('--save and each -o print their files framed', () async {
      final lines = await printed(() => microbench(
            ['--quick', '--save=run.jsonl', '-o', 'a.md', '-o', 'b.html'],
            () => closures('t', {'a': () => 1}),
          ));
      List<String> framed(String path) {
        final [begin, end] = frame(path, '');
        expect(lines, containsAllInOrder([begin, end]));
        return lines.sublist(lines.indexOf(begin) + 1, lines.indexOf(end));
      }

      final [saved] = Comparison.parseAll(framed('run.jsonl').join('\n'));
      expect(saved.suites.single.name, 't');
      expect(framed('a.md'), contains(startsWith('| t | a |')));
      expect(framed('b.html').join('\n'), contains('<table>'));
      // The first -o is printed as it comes, too.
      expect(lines.takeWhile((line) => !line.startsWith('#microbench:')),
          contains(startsWith('| t | a |')));
    });

    test('--baseline and --update are usage errors', () async {
      for (final (name, advice) in [
        (
          'baseline',
          'run the program with the microbench runner, which compares it for '
              'the program'
        ),
        ('update', 'measure every suite again with --save'),
      ]) {
        var ran = 0;
        final lines =
            await printed(() => microbench(['--$name=a.jsonl'], () => ran++));
        expect(ran, 0);
        expect(
            lines.first,
            'microbench: --$name reads a file, which needs dart:io; on the '
            'web, $advice');
      }
    });

    test('--list reads neither file', () async {
      final lines = await printed(() => microbench(
          ['--list', '--baseline=a.jsonl', '--update=b.jsonl'],
          () => closures('t', {'a': () => 1})));
      expect(lines, contains('t / a'));
    });
  });

  group('--processes', () {
    test('measures in one process, and says so', () async {
      var ran = 0;
      final lines =
          await printed(() => microbench(['--processes=2'], () => ran++));
      expect(ran, 1);
      expect(
          lines,
          contains(
              '--processes needs a native runtime; measuring in one process.'));
    });

    test('the --full default of 3 processes is silent', () async {
      var ran = 0;
      final lines = await printed(() => microbench(['--full'], () => ran++));
      expect(ran, 1);
      expect(lines, isEmpty);
    });
  });
}
