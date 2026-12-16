// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The native platform layer (lib/src/platform/platform_io.dart): the
// terminal, clocks, timers, the progress isolate, other processes and the
// environment. Its web twin is covered in platform_web_test.dart.

@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart';
import 'package:microbench/src/environment.dart';
import 'package:microbench/src/platform/platform_io.dart' as io;
import 'package:microbench/src/progress.dart' show ProgressMode;
import 'package:test/test.dart';

import '../io_utils.dart';

void main() {
  group('environment', () {
    final dir = buildDirPerTest('runtime_');

    test('the VM runs tests on the JIT', () {
      expect(detectRuntime(), 'jit');
    });

    // A Flutter profile build is compiled ahead of time, but sets
    // dart.vm.profile rather than dart.vm.product; the define stands in for
    // it on the JIT.
    test('a Flutter profile build runs AOT', () async {
      final script = writeIn(dir(), 'runtime.dart', '''
import 'package:microbench/src/environment.dart';

void main() => print(detectRuntime());
''');
      final result = await Process.run(Platform.resolvedExecutable,
          ['run', '--define=dart.vm.profile=true', script]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect('${result.stdout}'.trim(), 'aot');
    });

    test('the machine is described by describeEnvironment', () {
      expect(io.environmentLine(), describeEnvironment());
    });

    test('environment variables', () {
      expect(io.environmentVariable('PATH'), Platform.environment['PATH']);
      expect(io.environmentVariable('MICROBENCH_NO_SUCH_VARIABLE'), isNull);
    });

    test('files can be read', () {
      expect(io.readsFiles(), isTrue);
    });

    test('runtime, Dart, OS, CPUs, microbench, asserts, timer, summary, time',
        () {
      final env = currentEnvironment();
      expect(env.keys, [
        'runtime',
        'dart',
        'os',
        'cpus',
        'microbench',
        'asserts',
        'timer',
        'summary',
        'time',
      ]);
      expect(env['summary'], describeEnvironment());
      expect(env['dart'], Platform.version.split(' ').first);
      expect(env['os'], Platform.operatingSystem);
      expect(env['cpus'], '${Platform.numberOfProcessors}');
    });
  });

  group('progress platform', () {
    test('the terminal off a console: not the web, some size', () {
      final t = io.progressTerminal();
      expect(t.web, isFalse);
      expect(t.columns, greaterThan(0));
      expect(t.lines, greaterThan(0));
    });

    test('standard output: some size, and NO_COLOR read', () {
      final t = io.outputTerminal();
      expect(t.columns, greaterThan(0));
      expect(t.color, (Platform.environment['NO_COLOR'] ?? '').isEmpty);
    });

    test('not a child process; progress goes to standard error', () {
      expect(io.isProgressChild(), isFalse);
      expect(io.progressSink(), same(stderr));
      expect(io.standardError(), same(stderr));
    });

    test('the clock moves forward', () async {
      final clock = io.progressClock();
      final before = clock();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(clock(), greaterThan(before));
    });

    test('everyQuarterSecond ticks until stopped', () async {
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
        mode: ProgressMode.rich,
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
  });

  group('other processes', () {
    final dir = buildDirPerTest('processes_');

    test('no share of a measurement: no other process started this one', () {
      expect(io.processShare(), isNull);
    });

    test('selfCommand runs this program again on the JIT', () {
      final self = io.selfCommand();
      expect(self.executable, Platform.resolvedExecutable);
      expect(self.prefix, isNotEmpty);
    });

    test('runAgain starts a program and returns what it saved', () async {
      final script = writeIn(dir(), 'saver.dart', '''
import 'dart:convert';
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.contains('fail')) {
    stderr.write('failed on purpose');
    exitCode = 4;
    return;
  }
  if (Platform.environment['MICROBENCH_PROGRESS'] == '1') {
    stderr.writeln('\\u0001microbench-progress {"n":1}');
    stdout.writeln('ignored');
  }
  final env = jsonDecode(Platform.environment['MICROBENCH_ARGS']!) as List;
  final share = Platform.environment['MICROBENCH_PROCESS_SHARE'];
  final save = args.firstWhere((a) => a.startsWith('--save='));
  File(save.substring(7)).writeAsStringSync(jsonEncode([args, env, share]));
}
''');
      final command =
          (executable: Platform.resolvedExecutable, prefix: [script]);
      final states = <String>[];
      final text = await io.runAgain(['--quick', '--', 'own'],
          share: 3, command: command, onProgress: states.add);
      expect(states, ['{"n":1}']);
      // Without a listener, the program is not asked for its progress.
      await io.runAgain(['--quick'], share: 2, command: command);
      final [args as List, env as List, share] = jsonDecode(text) as List;
      expect(share, '3');
      // --save goes before --, after which the program's own arguments are.
      expect(args, hasLength(4));
      expect(args[0], '--quick');
      expect(args[1], startsWith('--save='));
      expect(args.sublist(2), ['--', 'own']);
      expect(env, args);

      expect(
        () => io.runAgain(['fail'], share: 2, command: command),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('failed on purpose'))),
      );
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
