// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/cli/command.dart';
import 'package:microbench/src/cli/runner.dart';
import 'package:microbench/src/platform/platform_io.dart' as io;
import 'package:microbench/src/run_main.dart'
    show
        ProgressPlatform,
        effectiveArgs,
        environmentSettings,
        progressElsewhereZoneKey,
        progressZoneKey,
        runAgainZoneKey,
        shareOptions;
import 'package:test/test.dart';

import 'utils.dart';

/// Exits with 0 when its arguments are exactly `x`, else 5.
const _okScript = '''
import 'dart:io';
void main(List<String> args) {
  exitCode = args.join(' ') == '-- x' ? 0 : 5;
}
''';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('microbench_'));
  tearDown(() {
    exitCode = 0;
    temp.deleteSync(recursive: true);
  });

  String path(String name) =>
      [temp.path, ...name.split('/')].join(Platform.pathSeparator);
  String write(String name, String text) {
    File(path(name))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    return path(name);
  }

  test('environment on the VM', () {
    expect(detectRuntime(), 'jit');
    final env = currentEnvironment();
    expect(env.keys, ['runtime', 'dart', 'os', 'cpus', 'time']);
    expect(env['dart'], Platform.version.split(' ').first);
    expect(env['os'], Platform.operatingSystem);
    expect(env['cpus'], '${Platform.numberOfProcessors}');
  });

  test('environmentSettings falls back to defaults on bad options', () {
    expect(environmentSettings(const ['--quick']).options,
        same(BenchmarkOptions.quick));
    expect(environmentSettings().options, isNull); // nothing set in tests
    // The program's own arguments follow --, and are not options.
    expect(environmentSettings(const ['--quick', '--', 'x', '--nope']).options,
        same(BenchmarkOptions.quick));
    final median = environmentSettings(const ['--statistic=median']).options!;
    expect(median.statistic, Statistic.median);
    expect(median.samples, BenchmarkOptions.standard.samples);
    for (final bad in [
      '',
      '--nope',
      '--format=nope',
      '--filter=(',
      '--statistic=mode',
      '--batch=0',
      '--batch=-5',
      '--batch=fast',
      '--help',
    ]) {
      final s = environmentSettings([bad]);
      expect(s.options, isNull, reason: bad);
      expect(s.filter, isNull, reason: bad);
      expect(s.verify, isFalse, reason: bad);
    }
  });

  test('effectiveArgs reads the define when args are empty', () {
    expect(effectiveArgs(['a'], '["b"]'), ['a']);
    expect(effectiveArgs([], '["b", 1]'), ['b', '1']);
    expect(() => effectiveArgs([], '{"b": 1}'), throwsFormatException);
    expect(effectiveArgs([], ''), isEmpty);
    expect(effectiveArgs([], '', null), isEmpty); // no variable set
  });

  test('effectiveArgs reads MICROBENCH_ARGS last', () {
    expect(effectiveArgs([], '', '["--filter=a b", "--quick"]'),
        ['--filter=a b', '--quick']);
    expect(
        effectiveArgs([], '', ' --quick   --verify '), ['--quick', '--verify']);
    expect(effectiveArgs([], '', '  '), isEmpty);
    expect(effectiveArgs([], '["--x"]', '--quick'), ['--x']);
    expect(effectiveArgs(['--y'], '', '--quick'), ['--y']);
  });

  test('a plain main reads options from MICROBENCH_ARGS', () async {
    // Inside the package, so that package:microbench resolves.
    final dir = (Directory('build')..createSync()).createTempSync('plain_');
    try {
      final script = File('${dir.path}/plain.dart')..writeAsStringSync('''
import 'package:microbench/microbench.dart';

void main() {
  group('g', () {
    benchmark('kept', () => 1);
    benchmark('dropped', () => 2);
  });
}
''');
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['run', script.path],
        environment: {
          'MICROBENCH_ARGS': '["--quick", "--format=md", "--filter=kept"]',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('| Benchmark | Variant | Rate |'));
      expect(result.stdout, contains('kept'));
      expect(result.stdout, isNot(contains('dropped')));
    } finally {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // build/ is ignored by git; a locked file can stay.
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a plain main of compare and runComparison reads MICROBENCH_ARGS',
      () async {
    // Inside the package, so that package:microbench resolves.
    final dir = (Directory('build')..createSync()).createTempSync('plain_');
    try {
      final script = File('${dir.path}/plain.dart')..writeAsStringSync('''
import 'package:microbench/microbench.dart';

Future<void> main() async {
  print('quick: \${BenchmarkSettings.current.options == BenchmarkOptions.quick}');
  await compare('cmp', {
    'kept': () => 'kept',
    'dropped': () => 'dropped',
  });
}
''');
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['run', script.path],
        environment: {
          'MICROBENCH_ARGS': '["--quick", "--format=md", "--filter=kept"]',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('quick: true'));
      expect(result.stdout, contains("| cmp | kept |"));
      // The row filter of MICROBENCH_ARGS reaches runComparison too.
      expect(result.stdout, isNot(contains('dropped')));
    } finally {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // build/ is ignored by git; a locked file can stay.
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('--processes', () {
    late Directory dir;
    setUp(() =>
        dir = (Directory('build')..createSync()).createTempSync('processes_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // build/ is ignored by git; a locked file can stay.
      }
    });

    // The other process checks the arguments it gets: report options left
    // out, measuring in one process, --save before the program's own ones.
    const program = '''
import 'dart:convert';
import 'dart:io';
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--processes=1')) {
    final save = args.firstWhere((a) => a.startsWith('--save='));
    final expected = ['--quick', '--filter=kept', '--processes=1',
        '--format=json', '--process-share=2', save, '--', 'own'];
    if (jsonEncode(args) != jsonEncode(expected)) {
      stderr.write('got \$args');
      exitCode = 5;
      return;
    }
    if (Platform.environment['FAIL_OTHER'] == '1') {
      exitCode = 3;
      return;
    }
  }
  await runMain(args, () {
    benchmark('kept', () => 1);
    benchmark('dropped', () => 2);
  });
}
''';

    Future<ProcessResult> run(List<String> args, {bool fail = false}) {
      final script = File('${dir.path}/program.dart')
        ..writeAsStringSync(program);
      return Process.run(Platform.resolvedExecutable, [script.path, ...args],
          environment: {'FAIL_OTHER': fail ? '1' : '0'});
    }

    test('pools the samples of every process', () async {
      final save = '${dir.path}/pooled.jsonl';
      final out = '${dir.path}/pooled.md';
      final result = await run([
        '--quick',
        '--processes=2',
        '--save=$save',
        '--out=$out',
        '--filter=kept',
        '--',
        'own',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      // Standard error is not a terminal: plain progress lines.
      expect(result.stderr, contains('microbench: quick, 2 processes'));
      expect(result.stderr, contains('[1/2] 1 Benchmarks / Rate / kept'));
      expect(result.stderr, contains('[1/2] process done: 1 cells in'));
      expect(result.stderr, contains('[2/2] 1/1 Benchmarks / Rate / kept'));
      expect(result.stderr, contains('microbench: 1 cells x 2 processes in'));
      final m = parseComparisons(File(save).readAsStringSync())
          .single
          .groups
          .single
          .rows
          .single
          .cells
          .single!;
      // Two processes of half the samples each.
      expect(m.samples, BenchmarkOptions.quick.samples);
      expect(m.marginMicros, greaterThan(0));
      expect(File(out).readAsStringSync(), contains('| kept |'));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a failing process sets exit code 1', () async {
      final result = await run(
          ['--quick', '--processes=2', '--filter=kept', '--', 'own'],
          fail: true);
      expect(result.exitCode, 1);
      expect(result.stdout,
          contains('a process of --processes failed with exit code 3'));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('in process: the other processes get the measuring options', () async {
      final fixedRow = FixedBenchmark('r', Measurement.fromSamples([1]));
      final calls = <List<String>>[];
      final save = '${dir.path}/in_process.jsonl';
      Future<String> other(
          List<String> args, void Function(String json)? onProgress) async {
        calls.add(args);
        final m = Measurement.fromSamples([100, 200], runs: 2);
        final table = Comparison(
            columns: ['c'],
            title: 'T',
            groups: [
              ComparisonGroup('g', [
                ComparisonRow('r', [m])
              ]),
            ]);
        return '${jsonEncode(table.toJson())}\n';
      }

      await runZoned(
        () => runMain([
          '--quick',
          '--processes=3',
          '--save=$save',
          '--format=md',
          '--threshold=9',
          '--',
          'own',
        ], () async {
          await runComparison(
            title: 'T',
            columns: ['c'],
            groups: {
              'g': (_) => [fixedRow]
            },
            out: StringBuffer(),
          );
        }),
        zoneValues: {runAgainZoneKey: other},
      );
      expect(calls, hasLength(2));
      expect(calls.first, [
        '--quick',
        '--processes=1',
        '--format=json',
        '--process-share=3',
        '--',
        'own',
      ]);
      // This process measures its third too.
      expect(fixedRow.lastOptions!.samples, 4);
      expect(fixedRow.lastOptions!.rounds, 2);
      final m = parseComparisons(File(save).readAsStringSync())
          .single
          .groups
          .single
          .rows
          .single
          .cells
          .single!;
      // This process's sample first, then each other process's.
      expect(m.sampleMicros, [1, 100, 200, 100, 200]);
      expect(m.runs, 5);
    });

    test('in process: a failing process stops before measuring', () async {
      var ran = false;
      await runZoned(
        () => runMain(['--processes=2'], () => ran = true),
        zoneValues: {
          runAgainZoneKey: (List<String> args,
                  void Function(String json)? onProgress) async =>
              throw StateError('boom'),
        },
      );
      expect(ran, isFalse);
      expect(exitCode, 1);
    });

    test('runAgain starts a program and returns what it saved', () async {
      final self = io.selfCommand();
      expect(self.executable, Platform.resolvedExecutable);
      expect(self.prefix, isNotEmpty); // tests run on the JIT

      final script = File('${dir.path}/saver.dart')..writeAsStringSync('''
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
  final save = args.firstWhere((a) => a.startsWith('--save='));
  File(save.substring(7)).writeAsStringSync(jsonEncode([args, env]));
}
''');
      final command =
          (executable: Platform.resolvedExecutable, prefix: [script.path]);
      final states = <String>[];
      final text = await io.runAgain(['--quick', '--', 'own'],
          command: command, onProgress: states.add);
      expect(states, ['{"n":1}']);
      // Without a listener, the program is not asked for its progress.
      await io.runAgain(['--quick'], command: command);
      final [args as List, env as List] = jsonDecode(text) as List;
      // --save goes before --, after which the program's own arguments are.
      expect(args, hasLength(4));
      expect(args[0], '--quick');
      expect(args[1], startsWith('--save='));
      expect(args.sublist(2), ['--', 'own']);
      expect(env, args);

      expect(
        () => io.runAgain(['fail'], command: command),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('failed on purpose'))),
      );
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a plain main pools through MICROBENCH_ARGS', () async {
      final script = File('${dir.path}/plain.dart')..writeAsStringSync('''
import 'package:microbench/microbench.dart';

void main() => benchmark('plain', () => 1);
''');
      final save = '${dir.path}/plain.jsonl';
      final result = await Process.run(
        Platform.resolvedExecutable,
        [script.path],
        environment: {
          'MICROBENCH_ARGS':
              jsonEncode(['--quick', '--processes=3', '--save=$save']),
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final m = parseComparisons(File(save).readAsStringSync())
          .single
          .groups
          .single
          .rows
          .single
          .cells
          .single!;
      expect(m.samples, BenchmarkOptions.quick.samples); // a third in each
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  test('a closure benchmark measures alone', () async {
    final m = await ClosureBenchmark('c', () => 1, size: 2).measure(single);
    expect(m.size, 2);
  });

  group('runMain', () {
    Map<String, List<Benchmark> Function(int)> groups(double micros) => {
          'g': (_) => [FixedBenchmark('r', fixed(micros))],
        };

    test('invalid arguments set exit code 64 and do not run the body',
        () async {
      for (final args in [
        ['--bogus'],
        ['--quick=1'],
        ['--out'],
        ['--format=pdf'],
        ['--threshold=abc'],
        ['--filter=('],
        ['--processes=0'],
        ['--processes=two'],
        ['--batch=0'],
        ['--progress=loud'],
        ['--process-share=0'],
        ['--process-share=x'],
      ]) {
        var ran = false;
        exitCode = 0;
        await runMain(args, () => ran = true);
        expect(ran, isFalse, reason: '$args');
        expect(exitCode, 64, reason: '$args');
      }
    });

    group('--progress', () {
      var now = 0;
      ProgressPlatform platform(StringBuffer sink,
              {bool terminal = true, bool child = false}) =>
          (
            terminal: (
              web: false,
              terminal: terminal,
              ansi: true,
              columns: 100,
              lines: 40,
              term: 'xterm',
              ci: false,
              color: false,
            ),
            sink: sink,
            // 0.3 s per reading, so every update is due.
            clock: () => now += 300000,
            child: child,
          );

      // A child process: its state lines, then its saved table.
      Future<String> child(
          List<String> args, void Function(String json)? onProgress) async {
        onProgress!('{"g":"g","c":"x","b":[{"n":"r","p":4,"w":1,"k":3,'
            '"e":2.5}],"r":1,"R":2,"q":2,"v":true,"n":0}');
        onProgress('{"g":"g","c":"x","b":[],"r":1,"R":2,"q":2,"v":true,'
            '"n":1,"d":"g / x / r"}');
        final table = Comparison(columns: [
          'x'
        ], groups: [
          ComparisonGroup('g', [
            ComparisonRow('r', [
              Measurement.fromSamples([2, 3])
            ])
          ]),
        ]);
        return '${jsonEncode(table.toJson())}\n';
      }

      test('rich: a panel on standard error, tables untouched', () async {
        final progress = StringBuffer();
        final out = StringBuffer();
        await runZoned(
          () => BenchmarkSettings(out: out).apply(() => runMain(
                ['--quick', '--processes=2', '--format=md'],
                () => runComparison(columns: [
                  'x'
                ], groups: {
                  'g': (_) => [ClosureBenchmark('r', () => 1)],
                }).then((_) => BenchmarkSettings.current.out!
                  ..writeln('note')
                  ..writeAll([1, 2], ',')
                  ..writeCharCode(0x21)),
              )),
          zoneValues: {
            progressZoneKey: platform(progress),
            runAgainZoneKey: child,
          },
        );
        final text = progress.toString();
        expect(text, contains('microbench · quick · 2 processes'));
        expect(text, contains('process 1/2'));
        expect(text, contains('round 2 of 2  ▶ B A'));
        expect(text, contains('measuring')); // the child's benchmark
        expect(text, contains('process 2/2'));
        expect(text, contains('cell 1 of 1'));
        expect(text, contains('\x1b[')); // drawn over in place
        expect(text, contains('\x1b[Jmicrobench: 1 cells x 2 processes in '));
        expect(out.toString(), isNot(contains('\x1b')));
        expect(out.toString(), contains('| g | r |'));
        expect(out.toString(), endsWith('note\n1,2!'));
      });

      group('drawn as in another isolate', () {
        Future<void> run(List<String> args, StringBuffer progress,
                {StringSink? out}) =>
            runZoned(
              () => (out == null
                      ? BenchmarkSettings.current
                      : BenchmarkSettings(out: out))
                  .apply(() => runMain(
                        ['--quick', '--processes=2', '--format=md', ...args],
                        () => runComparison(columns: [
                          'x'
                        ], groups: {
                          'g': (_) => [ClosureBenchmark('r', () => 1)],
                        }).then((_) => BenchmarkSettings.current.out!
                          ..writeln('note')
                          ..writeAll([1, 2], ',')
                          ..writeCharCode(0x21)),
                      )),
              zoneValues: {
                progressZoneKey: platform(progress),
                progressElsewhereZoneKey: true,
                runAgainZoneKey: child,
              },
            );

        test('console tables go through the display', () async {
          final progress = StringBuffer();
          await run([], progress);
          final text = progress.toString();
          expect(text, contains('process 1/2'));
          expect(text, contains('measuring')); // the child's benchmark
          expect(text, contains('| g | r |'));
          expect(text, contains('\x1b[Jmicrobench: 1 cells x 2 processes in '));
          // Cleared before the table, drawn again after it.
          expect(text.indexOf('\x1b[J| g | r |'), isNot(-1));
        });

        test('--out writes the file, and the display echoes it', () async {
          final dir = Directory.systemTemp.createTempSync('microbench');
          addTearDown(() => dir.deleteSync(recursive: true));
          final path = '${dir.path}/out.md';
          final progress = StringBuffer();
          await run(['--out=$path'], progress);
          expect(File(path).readAsStringSync(), contains('| g | r |'));
          expect(File(path).readAsStringSync(), endsWith('note\n1,2!'));
          expect(progress.toString(), contains('| g | r |'));
          expect(progress.toString(), contains('note\n'));
        });

        test('a sink of its own is written directly', () async {
          final progress = StringBuffer();
          final out = StringBuffer();
          await run([], progress, out: out);
          expect(out.toString(), contains('| g | r |'));
          expect(out.toString(), isNot(contains('\x1b')));
          expect(progress.toString(), isNot(contains('| g | r |')));
        });
      });

      test('line: one line rewritten in place', () async {
        final progress = StringBuffer();
        await runZoned(
          () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                ['--progress=line'],
                () => runComparison(columns: ['x'], groups: groups(1)),
              )),
          zoneValues: {progressZoneKey: platform(progress)},
        );
        final text = progress.toString();
        expect(text, contains('\rcell 1 g / x'));
        expect(text, isNot(contains('\x1b')));
      });

      test('auto is plain off a terminal, and off says nothing', () async {
        for (final (flag, expected) in [
          ('auto', 'microbench: standard, median\n'),
          ('off', ''),
        ]) {
          final progress = StringBuffer();
          await runZoned(
            () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                  ['--progress=$flag', '--statistic=median'],
                  () => runComparison(columns: ['x'], groups: groups(1)),
                )),
            zoneValues: {
              progressZoneKey: platform(progress, terminal: false),
            },
          );
          expect(progress.toString(),
              expected.isEmpty ? isEmpty : startsWith(expected),
              reason: flag);
        }
      });

      test('a child process sends its state to its parent', () async {
        final progress = StringBuffer();
        await runZoned(
          () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                ['--processes=1', '--format=json'],
                () => runComparison(columns: ['x'], groups: groups(1)),
              )),
          zoneValues: {progressZoneKey: platform(progress, child: true)},
        );
        final lines = progress.toString().trim().split('\n');
        expect(lines, everyElement(startsWith('\u0001microbench-progress {')));
        expect(lines.last, contains('"n":1,"d":"g / x / r"'));
      });

      test('a failing process clears the display', () async {
        final progress = StringBuffer();
        await runZoned(
          () => runMain(['--processes=2'], () {}),
          zoneValues: {
            progressZoneKey: platform(progress),
            runAgainZoneKey: (List<String> args,
                    void Function(String json)? onProgress) async =>
                throw StateError('boom'),
          },
        );
        expect(exitCode, 1);
        expect(progress.toString(), endsWith('\x1b[J'));
      });
    });

    test('--process-share measures a share of the samples', () async {
      BenchmarkOptions? seen;
      await runMain(['--quick', '--process-share=2', '--progress=off'],
          () => seen = BenchmarkSettings.current.options);
      expect(seen!.samples, 6);
      // Without a preset, a share of the standard options.
      await runMain(['--process-share=4', '--progress=off'],
          () => seen = BenchmarkSettings.current.options);
      expect(seen!.samples, 10);
      await runMain(
          ['--progress=off'], () => seen = BenchmarkSettings.current.options);
      expect(seen, isNull);
    });

    test('shareOptions splits samples, rounds and the time cap', () {
      const full = BenchmarkOptions.full;
      expect(shareOptions(full, 1), same(full));
      final third = shareOptions(full, 3);
      expect(third.samples, 40);
      expect(third.rounds, 3);
      expect(third.duration, const Duration(microseconds: 3333333));
      expect(third.warmup, full.warmup);
      expect(third.batchTarget, full.batchTarget);
      expect(third.statistic, full.statistic);
      // At least one sample, and 2 rounds when there were 2 or more.
      final tiny =
          shareOptions(const BenchmarkOptions(samples: 2, rounds: 4), 5);
      expect(tiny.samples, 1);
      expect(tiny.rounds, 2);
      expect(shareOptions(const BenchmarkOptions(rounds: 1), 5).rounds, 1);
    });

    test('--out picks the format from the extension', () async {
      for (final ext in ['md', 'html', 'htm', 'json', 'jsonl', 'txt']) {
        final out = path('report.$ext');
        await runMain(['--out=$out'],
            () => runComparison(title: 'T', columns: ['x'], groups: groups(1)));
        final text = File(out).readAsStringSync();
        expect(
          text,
          ext == 'md'
              ? startsWith('### T')
              : ext.startsWith('htm')
                  ? contains('<table>')
                  : ext.startsWith('json')
                      ? startsWith('{')
                      : startsWith('T\n='),
          reason: ext,
        );
      }
    });

    test('--out and --format reach a renderer from BenchmarkSettings.formats',
        () async {
      const csv = _CsvWriter();
      const settings = BenchmarkSettings(formats: {'csv': csv});
      final file = path('custom/report.csv');
      await settings.apply(() => runMain(
            ['--out=$file'],
            () => runComparison(columns: ['x'], groups: groups(1)),
          ));
      expect(File(file).readAsStringSync(), startsWith('group,row,column\n'));
      final out = StringBuffer();
      await BenchmarkSettings(formats: {'csv': csv}, out: out)
          .apply(() => runMain(
                ['--format=csv'],
                () => runComparison(columns: ['x'], groups: groups(1)),
              ));
      expect(out.toString(), startsWith('group,row,column\n'));
    });

    test('--save and --baseline', () async {
      final saved = path('results/base.jsonl');
      await runMain(['--save=$saved'],
          () => runComparison(columns: ['x'], groups: groups(10)));
      expect(parseComparisons(File(saved).readAsStringSync()), hasLength(1));

      final out = path('same.txt');
      await runMain(['--baseline=$saved', '--out=$out'],
          () => runComparison(columns: ['x'], groups: groups(10)));
      expect(exitCode, 0);
      expect(File(out).readAsStringSync(), contains('Compared with $saved:'));

      await runMain(['--baseline=$saved', '--threshold=10', '--out=$out'],
          () => runComparison(columns: ['x'], groups: groups(20)));
      expect(exitCode, 1);
      expect(File(out).readAsStringSync(), contains('regression'));
    });
  });

  group('planRun', () {
    test('every target', () {
      final dart = Platform.resolvedExecutable;
      expect(
          planRun('b/x_benchmark.dart', 'jit', arguments: ['-q']).single,
          isA<RunCommand>().having((s) => s.arguments, 'arguments',
              ['run', 'b/x_benchmark.dart', '-q']));
      final aot =
          planRun(r'b\x.dart', 'aot', outputDir: 'o').cast<RunCommand>();
      expect(aot[0].executable, dart);
      expect(aot[0].arguments.last, Platform.isWindows ? 'o/x.exe' : 'o/x');
      expect(aot[1].arguments, isEmpty);
      final [jsRunner as WriteFile, jsCompile as RunCommand, jsNode] =
          planRun('x.dart', 'js', arguments: ['a b']);
      expect(jsRunner.path, 'build/microbench/x.run.cjs');
      // dart2js output needs the browser's `self` for its timers.
      expect(jsRunner.content, startsWith('globalThis.self = globalThis;'));
      expect(jsRunner.content, contains("require('./x.js')"));
      expect(jsCompile.arguments, contains('-Dmicrobench.args=["a b"]'));
      expect(jsNode.toString(), 'node build/microbench/x.run.cjs');
      final [wasmRunner as WriteFile, wasmCompile as RunCommand, wasmNode] =
          planRun('x.dart', 'wasm');
      expect(wasmRunner.path, 'build/microbench/x.run.mjs');
      expect(wasmRunner.content, contains("'x.wasm'"));
      expect(wasmCompile.arguments, contains('wasm'));
      expect(wasmRunner.toString(), 'write build/microbench/x.run.mjs');
      expect(
          (wasmNode as RunCommand).arguments, ['build/microbench/x.run.mjs']);
      expect(() => planRun('x.dart', 'native'), throwsArgumentError);
    });
  });

  test('findBenchmarks', () {
    final a = write('b/a_benchmark.dart', '');
    final c = write('b/sub/c_benchmark.dart', '');
    write('b/helper.dart', '');
    final file = write('other.dart', '');
    expect(findBenchmarks([path('b'), file]), [a, c, file]);
    expect(() => findBenchmarks([path('missing')]),
        throwsA(isA<FileSystemException>()));
  });

  group('runBenchmarks', () {
    test('runs each program and reports failures', () async {
      write('b/ok_benchmark.dart', _okScript);
      write('b/env_benchmark.dart', '''
import 'dart:io';
void main() {
  exitCode = Platform.environment['MICROBENCH_ARGS'] == '["--","x"]' ? 0 : 7;
}
''');
      write(
          'b/fail_benchmark.dart',
          'import "dart:io";\n'
              'void main() { exitCode = 3; }\n');
      final lines = <String>[];
      final code = await runBenchmarks(
        [path('b')],
        targets: ['jit'],
        arguments: ['--', 'x'],
        outputDir: path('out'),
        log: lines.add,
      );
      expect(code, 1);
      expect(lines, hasLength(4));
      expect(lines[0], contains('env_benchmark.dart (jit)'));
      expect(lines[1], contains('fail_benchmark.dart (jit)'));
      expect(lines[2], startsWith('Failed with exit code 3: '));
      expect(lines[3], contains('ok_benchmark.dart (jit)'));
    });

    test('reports an OS process launch failure for each program', () async {
      final first = write('first.dart', 'void main() {}');
      final second = write('second.dart', 'void main() {}');
      final lines = <String>[];
      // Exceed the OS command-line limit without depending on installed tools.
      final code = await runBenchmarks([first, second],
          targets: ['jit'],
          arguments: ['x' * (4 << 20)],
          outputDir: path('out'),
          log: lines.add);
      expect(code, 1);
      expect(lines.where((s) => s.startsWith('Failed to start')), hasLength(2));
    });

    test('missing node still runs the next target', () async {
      final script =
          write('portable.dart', "void main() => print('ran portable');");
      final result = await Process.run(Platform.resolvedExecutable, [
        'bin/microbench.dart',
        '--target=js,jit',
        '--out-dir=${path('out')}',
        script,
      ], environment: {
        'PATH': temp.path
      });
      expect(result.exitCode, 1);
      expect(result.stdout, contains('Failed to start node'));
      expect(result.stdout, contains('ran portable'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('writes the wasm runner', () async {
      final script = write('ok_benchmark.dart', _okScript);
      // Compiling needs Dart 3.3 and running Node.js 22; only the runner
      // file, written first, is checked.
      await runBenchmarks(
        [script],
        targets: ['wasm'],
        arguments: ['x'],
        outputDir: path('out'),
        log: (_) {},
      );
      expect(File(path('out/ok_benchmark.run.mjs')).existsSync(), isTrue);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('microbenchCommand', () {
    Future<({int code, String output})> command(List<String> args) async {
      final lines = <String>[];
      final code = await microbenchCommand(args, log: lines.add);
      return (code: code, output: lines.join('\n'));
    }

    test('help and usage errors', () async {
      expect(await command(['help']), (code: 0, output: microbenchUsage));
      expect(await command(['--help']), (code: 0, output: microbenchUsage));
      expect(await command(['-h']), (code: 0, output: microbenchUsage));
      expect((await command(['--bogus'])).code, 64);
      expect((await command(['run', '--bogus'])).code, 64);
      expect((await command(['run', '--target=native', path('.')])).code, 64);
      expect((await command(['diff', 'a'])).code, 64);
      expect((await command(['diff', '--bogus', 'a', 'b'])).code, 64);
      expect((await command(['diff', '--threshold=x', 'a', 'b'])).code, 64);
      expect((await command(['pool', 'a'])).code, 64);
      expect((await command(['pool', '--bogus', 'a', 'b'])).code, 64);
      expect((await command(['pool', '--format=pdf', 'a', 'b'])).code, 64);
      expect((await command(['pool', 'missing_a', 'missing_b'])).code, 1);
    });

    test('pool pools saved runs and writes them', () async {
      Comparison run(List<double> samples) => Comparison(
            columns: ['c'],
            title: 'T',
            groups: [
              ComparisonGroup('g', [
                ComparisonRow('r', [Measurement.fromSamples(samples, size: 4)]),
              ]),
            ],
          );
      final a = write('a.jsonl', '${jsonEncode(run([1, 2]).toJson())}\n');
      final b = write('b.jsonl', '${jsonEncode(run([3, 4]).toJson())}\n');
      final out = path('pooled.md');
      final save = path('pooled.jsonl');
      final result =
          await command(['pool', '--out=$out', '--save=$save', a, b]);
      expect(result.code, 0);
      expect(result.output, startsWith('### T'));
      expect(File(out).readAsStringSync(), startsWith('### T'));
      final m = parseComparisons(File(save).readAsStringSync())
          .single
          .groups
          .single
          .rows
          .single
          .cells
          .single!;
      expect(m.sampleMicros, [1, 2, 3, 4]);
      expect(m.size, 4);

      final text = await command(['pool', a, b]);
      expect(text.output, startsWith('T\n='));
    });

    void expectStarter(({int code, String output}) result, String message) {
      final (:code, :output) = result;
      expect(code, 1);
      expect(output, startsWith(message));
      expect(output, contains('benchmark/example_benchmark.dart'));
      expect(output, contains("benchmark('join words'"));
      expect(output, contains('dart run microbench --quick'));
    }

    test('forwards direct options and preserves everything after --', () async {
      final script = write('options.dart', '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final expected = ['--quick', '--filter=a b', '--verify', '--', '--custom', 'x'];
  if (jsonEncode(args) != jsonEncode(expected) ||
      Platform.environment['MICROBENCH_ARGS'] != jsonEncode(expected)) exitCode = 1;
}
''');
      final result = await command([
        '--quick',
        script,
        '--target=jit',
        '--out-dir=${path('out')}',
        '--filter=a b',
        '--verify',
        '--',
        '--custom',
        'x'
      ]);
      expect(result.code, 0);
    });

    test('missing files', () async {
      expect((await command(['run', path('missing')])).code, 1);
      // Not a command, so a path for run.
      expect(await command(['frob']),
          (code: 1, output: 'microbench: No such file or directory: frob'));
      final none = await command(['run', '--target=jit', temp.path]);
      expectStarter(none, 'No benchmark programs found in ${temp.path}');
      expect((await command(['diff', path('a'), path('b')])).code, 1);
    });

    test('run is the default command', () async {
      final script = write('ok_benchmark.dart', _okScript);
      final result = await command([
        '--target=jit',
        '--out-dir=${path('out')}',
        script,
        '--',
        'x',
      ]);
      expect(result.code, 0);
    });

    test('run defaults to the benchmark folder', () async {
      for (final args in [
        <String>[],
        ['run']
      ]) {
        final result = await IOOverrides.runZoned(
          () => command(args),
          getCurrentDirectory: () => temp,
        );
        // No benchmark folder in the temporary directory.
        expectStarter(
            result, 'microbench: No such file or directory: benchmark');
      }
    });

    test('diff', () async {
      final before = write('before.json', '${_json(await _table(10))}\n');
      final after = write('after.json', '${_json(await _table(12))}\n');
      expect((await command(['diff', before, after])).code, 1);
      expect(
          (await command(['diff', '--threshold=50', before, after])).code, 0);
    });
  });
}

Future<Comparison> _table(double micros) => runComparison(
      columns: ['x'],
      groups: {
        'g': (_) => [FixedBenchmark('r', fixed(micros))],
      },
      out: StringBuffer(),
    );

String _json(Comparison t) => const JsonTableRenderer().render(t).trim();

/// A renderer of one's own, to check that `--format` and `--out` can name it.
class _CsvWriter extends TableRenderer {
  const _CsvWriter();

  @override
  String header(Comparison table) => 'group,row,column\n';

  @override
  String group(Comparison table, ComparisonGroup group) => '';

  @override
  String footer(Comparison table) => '';
}
