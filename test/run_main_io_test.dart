// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// runMain's native features: other processes (--processes), the progress
// display, report files (--out, --save, --baseline), exit codes and
// MICROBENCH_ARGS in real programs. The web-safe options are in
// run_main_test.dart.

@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/engine.dart' show measureAll;
import 'package:microbench/src/environment.dart' show currentEnvironment;
import 'package:microbench/src/run_main.dart'
    show
        ProgressPlatform,
        progressElsewhereZoneKey,
        progressZoneKey,
        runAgainZoneKey;
import 'package:test/test.dart';

import 'io_utils.dart';
import 'utils.dart';

/// A stand-in for another process that fails to start.
Future<String> failingProcess(
        List<String> args, void Function(String json)? onProgress) async =>
    throw StateError('boom');

/// The line that ends a Markdown or HTML report of `runMain` on this
/// machine.
final measuredOn = '> Measured on ${environmentSummary()}\n';

/// Runs [script] with `dart run` and [environment].
Future<ProcessResult> dartRun(String script, Map<String, String> environment) =>
    Process.run(Platform.resolvedExecutable, ['run', script],
        environment: environment);

void main() {
  final temp = tempDirPerTest();

  group('MICROBENCH_ARGS in a plain main', () {
    final dir = buildDirPerTest('plain_');
    const args = '["--quick", "--format=md", "--filter=kept"]';

    test('reaches benchmark and group', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'package:microbench/microbench.dart';

void main() {
  group('g', () {
    benchmark('kept', () => 1);
    benchmark('dropped', () => 2);
  });
}
''');
      final result = await dartRun(script, {'MICROBENCH_ARGS': args});
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('| Benchmark | Variant | Rate |'));
      expect(result.stdout, contains('kept'));
      expect(result.stdout, isNot(contains('dropped')));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('reaches runComparison and the settings', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'dart:io';

import 'package:microbench/microbench.dart';

Future<void> main() async {
  print('quick: \${BenchmarkSettings.current.options == BenchmarkOptions.quick}');
  await runComparison(
    columns: ['Rate'],
    metric: Metric.rate,
    groups: {
      'cmp': (_) => [
            SyncBenchmark.from('kept', () => 'kept'),
            SyncBenchmark.from('dropped', () => 'dropped'),
          ],
    },
    out: stdout,
  );
}
''');
      final result = await dartRun(script, {'MICROBENCH_ARGS': args});
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('quick: true'));
      expect(result.stdout, contains('| cmp | kept |'));
      expect(result.stdout, isNot(contains('dropped')));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('--processes pools a plain main', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'package:microbench/microbench.dart';

void main() => benchmark('plain', () => 1);
''');
      final save = pathIn(dir(), 'plain.jsonl');
      final result = await Process.run(Platform.resolvedExecutable, [
        script
      ], environment: {
        'MICROBENCH_ARGS':
            jsonEncode(['--quick', '--processes=3', '--save=$save']),
      });
      expect(result.exitCode, 0, reason: '${result.stderr}');
      // A third of the samples in each process.
      expect(savedCell(save).samples, BenchmarkOptions.quick.samples);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('--processes in real processes', () {
    final dir = buildDirPerTest('processes_');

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
      final script = writeIn(dir(), 'program.dart', program);
      return Process.run(Platform.resolvedExecutable, [script, ...args],
          environment: {'FAIL_OTHER': fail ? '1' : '0'});
    }

    test('pools the samples of every process, with plain progress', () async {
      final save = pathIn(dir(), 'pooled.jsonl');
      final out = pathIn(dir(), 'pooled.md');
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
      // Counted before the first process, the total shows from the start.
      expect(result.stderr, contains('[1/2] 1/1 Benchmarks / Rate / kept'));
      expect(result.stderr, contains('[1/2] process done: 1 cells in'));
      expect(result.stderr, contains('[2/2] 1/1 Benchmarks / Rate / kept'));
      expect(result.stderr, contains('microbench: 1 cells x 2 processes in'));
      final m = savedCell(save);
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
  });

  group('--processes in this process', () {
    test('the other processes get the measuring options', () async {
      final fixedRow = FixedBenchmark('r', Measurement.fromSamples([1]));
      final calls = <List<String>>[];
      final save = pathIn(temp(), 'in_process.jsonl');
      Future<String> other(
          List<String> args, void Function(String json)? onProgress) async {
        calls.add(args);
        final table = oneColumn('T', {
          'r': Measurement.fromSamples([100, 200], runs: 2)
        });
        return '${jsonEncode(table.toJson())}\n';
      }

      await quiet(() => runZoned(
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
                columns: ['x'],
                groups: {
                  'g': (_) => [fixedRow]
                },
                out: StringBuffer(),
              );
            }),
            zoneValues: {runAgainZoneKey: other},
          ));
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
      final m = savedCell(save);
      // This process's sample first, then each other process's.
      expect(m.sampleMicros, [1, 100, 200, 100, 200]);
      expect(m.runs, 5);
    });

    test('a failing process stops before measuring, exit code 1', () async {
      var runs = 0;
      await quiet(() => runZoned(
            () => runMain(['--processes=2'], () => runs++),
            zoneValues: {runAgainZoneKey: failingProcess},
          ));
      // Only to count its cells, before the other process.
      expect(runs, 1);
      expect(exitCode, 1);
    });

    test('--process-share measures a share of the samples', () async {
      BenchmarkOptions? seen;
      await quiet(() => runMain(
          ['--quick', '--process-share=2', '--progress=off'],
          () => seen = BenchmarkSettings.current.options));
      expect(seen!.samples, 6);
      // Without a preset, a share of the standard options.
      await quiet(() => runMain(['--process-share=4', '--progress=off'],
          () => seen = BenchmarkSettings.current.options));
      expect(seen!.samples, 10);
      await quiet(() => runMain(
          ['--progress=off'], () => seen = BenchmarkSettings.current.options));
      expect(seen, isNull);
    });
  });

  group('--progress', () {
    var now = 0;
    ProgressPlatform platform(StringBuffer sink,
            {bool terminal = true, bool child = false, int lines = 40}) =>
        (
          terminal: (
            web: false,
            terminal: terminal,
            ansi: true,
            columns: 100,
            lines: lines,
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
      final table = oneColumn(null, {
        'r': Measurement.fromSamples([2, 3])
      });
      return '${jsonEncode(table.toJson())}\n';
    }

    /// Measures `g / x / r`, then writes a note to the output.
    Future<void> body() => runComparison(columns: [
          'x'
        ], groups: {
          'g': (_) => [ClosureBenchmark('r', () => 1)],
        }).then((_) => BenchmarkSettings.current.out!
          ..writeln('note')
          ..writeAll([1, 2], ',')
          ..writeCharCode(0x21));

    test('rich: a panel on standard error, tables untouched', () async {
      final progress = StringBuffer();
      final out = StringBuffer();
      await quiet(() => runZoned(
            () => BenchmarkSettings(out: out).apply(() =>
                runMain(['--quick', '--processes=2', '--format=md'], body)),
            zoneValues: {
              progressZoneKey: platform(progress),
              runAgainZoneKey: child,
            },
          ));
      final text = progress.toString();
      expect(text, contains('microbench · quick · 2 processes'));
      expect(text, contains('process 1/2'));
      expect(text, contains('round 2/2  ▶ B A'));
      expect(text, contains('● r')); // the child's benchmark
      expect(text, contains('process 2/2'));
      expect(text, contains('cell 1 of 1'));
      expect(text, contains('\x1b[')); // drawn over in place
      expect(text, contains('\x1b[Jmicrobench: 1 cells x 2 processes in '));
      expect(out.toString(), isNot(contains('\x1b')));
      expect(out.toString(), contains('| g | r |'));
      expect(out.toString(), endsWith('note\n1,2!$measuredOn'));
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
                    body)),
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
        expect(text, contains('● r')); // the child's benchmark
        expect(text, contains('| g | r |'));
        expect(text, contains('\x1b[Jmicrobench: 1 cells x 2 processes in '));
        // Cleared before the table, drawn again after it.
        expect(text.indexOf('\x1b[J| g | r |'), isNot(-1));
      });

      test('--out writes the file, and the display echoes it', () async {
        final path = pathIn(temp(), 'out.md');
        final progress = StringBuffer();
        await run(['--out=$path'], progress);
        expect(File(path).readAsStringSync(), contains('| g | r |'));
        expect(
            File(path).readAsStringSync(), endsWith('note\n1,2!$measuredOn'));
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

    test('rich on a short terminal: one line rewritten in place, no escapes',
        () async {
      final progress = StringBuffer();
      await quiet(() => runZoned(
            () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                  ['--progress=rich'],
                  () => runComparison(columns: ['x'], groups: oneRow(1)),
                )),
            zoneValues: {progressZoneKey: platform(progress, lines: 1)},
          ));
      final text = progress.toString();
      // Counted first, the total shows before the cell is measured.
      expect(text, startsWith('cell 1/1 '));
      expect(text, contains('\rcell 1/1 g / x'));
      expect(text, isNot(contains('\x1b')));
    });

    group('counting cells first', () {
      /// The one-line progress of `runMain` with [args] and [body], on a
      /// terminal too short for the panel, whose prints go to [onPrint].
      Future<String> lineProgress(
        List<String> args,
        FutureOr<void> Function() body, [
        void Function(String line)? onPrint,
      ]) async {
        final progress = StringBuffer();
        await quiet(() => runZoned(
              () => BenchmarkSettings(out: StringBuffer())
                  .apply(() => runMain(['--progress=rich', ...args], body)),
              zoneValues: {progressZoneKey: platform(progress, lines: 1)},
              zoneSpecification: ZoneSpecification(
                  print: (_, __, ___, line) => onPrint?.call(line)),
            ));
        return progress.toString();
      }

      test('counts rows the filter keeps, times columns, and prints nothing',
          () async {
        final printed = <String>[];
        final text = await lineProgress(['--filter=keep'], () async {
          print('heading');
          await runComparison(columns: [
            'x',
            'y'
          ], groups: {
            'g': (_) => [
                  FixedBenchmark('keep', fixed(1)),
                  FixedBenchmark('drop', fixed(1)),
                ],
          });
        }, printed.add);
        expect(text, startsWith('cell 1/2 '));
        // Printed by the measuring pass only.
        expect(printed, ['heading']);
      });

      test('a body that measures on its own leaves the total unknown',
          () async {
        final text = await lineProgress([], () async {
          await measureAll([ClosureBenchmark('m', () => 1)], options: single);
          await runComparison(columns: ['x'], groups: oneRow(1));
        });
        // Known only once the process ends.
        expect(text, startsWith('cell 1  '));
        expect(text, contains('\rcell 1 g / x'));
      });

      test('with --update, counts only the groups measured again', () async {
        final file = pathIn(temp(), 'counted.jsonl');
        Future<void> body() => runComparison(
            title: 'T',
            columns: ['x', 'y'],
            groups: {...oneRow(1), 'h': oneRow(1)['g']!});
        await quiet(() => runMain(['--save=$file'], body));
        final text =
            await lineProgress(['--update=$file', '--filter=^T / h'], body);
        expect(text, startsWith('cell 1/2 '));
        expect(text, isNot(contains('/4')));
      });

      test('a body that throws while counting leaves the total unknown',
          () async {
        var calls = 0;
        final text = await lineProgress([], () async {
          if (calls++ == 0) throw StateError('only while counting');
          await runComparison(columns: ['x'], groups: oneRow(1));
        });
        expect(calls, 2);
        expect(text, contains('\rcell 1 g / x'));
      });
    });

    for (final (flag, expected) in [
      ('auto', 'microbench: standard, median\n'),
      ('off', ''),
    ]) {
      test('off a terminal, --progress=$flag writes ${jsonEncode(expected)}',
          () async {
        final progress = StringBuffer();
        await quiet(() => runZoned(
              () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                    ['--progress=$flag', '--statistic=median'],
                    () => runComparison(columns: ['x'], groups: oneRow(1)),
                  )),
              zoneValues: {
                progressZoneKey: platform(progress, terminal: false)
              },
            ));
        expect(progress.toString(),
            expected.isEmpty ? isEmpty : startsWith(expected));
      });
    }

    test('a child process sends its state to its parent', () async {
      final progress = StringBuffer();
      await quiet(() => runZoned(
            () => BenchmarkSettings(out: StringBuffer()).apply(() => runMain(
                  ['--processes=1', '--format=json'],
                  () => runComparison(columns: ['x'], groups: oneRow(1)),
                )),
            zoneValues: {progressZoneKey: platform(progress, child: true)},
          ));
      final lines = progress.toString().trim().split('\n');
      expect(lines, everyElement(startsWith('\u0001microbench-progress {')));
      expect(lines.last, contains('"n":1,"d":"g / x / r"'));
    });

    test('a failing process clears the display', () async {
      final progress = StringBuffer();
      await quiet(() => runZoned(
            () => runMain(['--processes=2'], () {}),
            zoneValues: {
              progressZoneKey: platform(progress),
              runAgainZoneKey: failingProcess,
            },
          ));
      expect(exitCode, 1);
      expect(progress.toString(), endsWith('\x1b[J'));
    });
  });

  group('report files', () {
    for (final (ext, start, end) in [
      ('md', '### T', '|\n\n$measuredOn'),
      ('html', '<table>', '</table>\n\n$measuredOn'),
      ('htm', '<table>', '</table>\n\n$measuredOn'),
      ('json', '{', '}\n'),
      ('jsonl', '{', '}\n'),
      ('txt', 'T\n=', '\n\n'),
    ]) {
      test('--out=report.$ext writes that format', () async {
        final out = pathIn(temp(), 'report.$ext');
        await quiet(() => runMain(
            ['--out=$out'],
            () =>
                runComparison(title: 'T', columns: ['x'], groups: oneRow(1))));
        final text = File(out).readAsStringSync();
        expect(
            text, ext.startsWith('htm') ? contains(start) : startsWith(start));
        expect(text, endsWith(end));
      });
    }

    test('the machine follows the last table only, once', () async {
      final out = StringBuffer();
      await quiet(() => BenchmarkSettings(out: out).apply(() => runMain(
            ['--format=md'],
            () async {
              await runComparison(columns: ['x'], groups: oneRow(1));
              await runComparison(columns: ['x'], groups: oneRow(2));
            },
          )));
      expect(out.toString(), endsWith('|\n\n$measuredOn'));
      expect('Measured on'.allMatches(out.toString()), hasLength(1));
    });

    test('nothing names the machine without a chosen format, or a table',
        () async {
      final out = StringBuffer();
      await quiet(() => BenchmarkSettings(out: out).apply(() => runMain(
            [],
            () => runComparison(columns: ['x'], groups: oneRow(1)),
          )));
      expect(out.toString(), contains('| g | r |'));
      expect(out.toString(), isNot(contains('Measured on')));
      out.clear();
      await quiet(() => BenchmarkSettings(out: out).apply(() => runMain(
            ['--format=md'],
            () => BenchmarkSettings.current.out!.write('no benchmarks\n'),
          )));
      expect(out.toString(), 'no benchmarks\n');
    });

    test('--out and --format reach a renderer of BenchmarkSettings.formats',
        () async {
      const csv = CsvRenderer();
      final file = pathIn(temp(), 'custom/report.csv');
      await quiet(() =>
          const BenchmarkSettings(formats: {'csv': csv}).apply(() => runMain(
                ['--out=$file'],
                () => runComparison(columns: ['x'], groups: oneRow(1)),
              )));
      expect(File(file).readAsStringSync(), startsWith('group,row,column\n'));
      final out = StringBuffer();
      await quiet(() => BenchmarkSettings(formats: {'csv': csv}, out: out)
          .apply(() => runMain(
                ['--format=csv'],
                () => runComparison(columns: ['x'], groups: oneRow(1)),
              )));
      expect(out.toString(), startsWith('group,row,column\n'));
    });

    test('--save, then --baseline: exit 0 unchanged, 1 on a regression',
        () async {
      final saved = pathIn(temp(), 'results/base.jsonl');
      await quiet(() => runMain(['--save=$saved'],
          () => runComparison(columns: ['x'], groups: oneRow(10))));
      expect(parseComparisons(File(saved).readAsStringSync()), hasLength(1));

      final out = pathIn(temp(), 'same.txt');
      await quiet(() => runMain(['--baseline=$saved', '--out=$out'],
          () => runComparison(columns: ['x'], groups: oneRow(10))));
      expect(exitCode, 0);
      expect(File(out).readAsStringSync(), contains('Compared with $saved:'));

      await quiet(() => runMain(
          ['--baseline=$saved', '--threshold=10', '--out=$out'],
          () => runComparison(columns: ['x'], groups: oneRow(20))));
      expect(exitCode, 1);
      expect(File(out).readAsStringSync(), contains('regression'));
    });

    test('--save and --baseline of one file compare with what it held',
        () async {
      final file = pathIn(temp(), 'same.jsonl');
      await quiet(() => runMain(['--save=$file'],
          () => runComparison(columns: ['x'], groups: oneRow(10))));
      await quiet(() => runMain(['--save=$file', '--baseline=$file'],
          () => runComparison(columns: ['x'], groups: oneRow(20))));
      expect(exitCode, 1);
      expect(savedCell(file).runtimeMicros, 20);
    });
  });

  group('--update', () {
    late String file;
    var micros = 10.0;

    /// A header line, then table T: groups g and h of one row r, each
    /// measuring [micros] per run.
    Future<void> body() async {
      BenchmarkSettings.current.out!.write('# Header\n\n');
      await runComparison(title: 'T', columns: [
        'x'
      ], groups: {
        for (final g in ['g', 'h'])
          g: (_) => [
                FixedBenchmark('r', Measurement.fromSamples([micros]))
              ],
      });
    }

    List<Measurement> savedCells() => [
          for (final g
              in parseComparisons(File(file).readAsStringSync()).single.groups)
            g.rows.single.cells.single!,
        ];

    setUp(() async {
      file = pathIn(temp(), 'all.jsonl');
      micros = 10;
      await quiet(() => runMain(['--save=$file'], body));
      micros = 20;
      // The clock can stand still for a tick (15.6 ms on Windows): wait
      // until it moves, so a cell measured again is newer than the saved
      // one, as it always is in a real run.
      final saved = DateTime.now();
      while (!DateTime.now().isAfter(saved)) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });

    test('measures what --filter matches, and writes the whole report',
        () async {
      final [g, _] = savedCells();
      final out = pathIn(temp(), 'report.md');
      await quiet(() => runMain(
          ['--update=$file', '--filter=^T / h', '--save=$file', '--out=$out'],
          body));
      expect(exitCode, 0);
      final [keptG, newH] = savedCells();
      expect(keptG.sampleMicros, [10]);
      expect(keptG.measuredAt, g.measuredAt);
      expect(newH.sampleMicros, [20]);
      expect(newH.measuredAt!.isAfter(g.measuredAt!), true);
      final table = parseComparisons(File(file).readAsStringSync()).single;
      expect(
          File(out).readAsStringSync(),
          '# Header\n\n${const MarkdownTableRenderer().render(table)}'
          '$measuredOn');
    });

    test('--baseline of the same file compares with what it held', () async {
      final out = pathIn(temp(), 'compared.txt');
      await quiet(() => runMain([
            '--update=$file',
            '--filter=h',
            '--save=$file',
            '--baseline=$file',
            '--out=$out',
          ], body));
      expect(exitCode, 1);
      expect(File(out).readAsStringSync(),
          contains('1 regression, 1 not measured again'));
    });

    test('the other processes measure the same groups, and this one merges',
        () async {
      final calls = <List<String>>[];
      Future<String> other(
          List<String> args, void Function(String json)? onProgress) async {
        calls.add(args);
        final table = Comparison(title: 'T', columns: [
          'x'
        ], groups: [
          ComparisonGroup('h', [
            ComparisonRow('r', [
              Measurement.fromSamples([100])
            ]),
          ]),
        ]);
        return '${jsonEncode(table.toJson())}\n';
      }

      await quiet(() => runZoned(
            () => runMain([
              '--processes=2',
              '--update=$file',
              '--filter=h',
              '--force',
              '--save=$file',
            ], body),
            zoneValues: {runAgainZoneKey: other},
          ));
      expect(calls.single, [
        '--update=$file',
        '--filter=h',
        '--processes=1',
        '--format=json',
        '--process-share=2',
      ]);
      expect([
        for (final m in savedCells()) m.sampleMicros
      ], [
        [10],
        [20, 100]
      ]);
    });

    test('refuses a file from another environment, unless --force', () async {
      final other = Comparison(
        title: 'T',
        columns: ['x'],
        environment: {...currentEnvironment(), 'dart': '0.0.1', 'cpus': '1'},
        groups: [
          ComparisonGroup('g', [
            ComparisonRow('r', [
              Measurement.fromSamples([10])
            ]),
          ]),
        ],
      );
      final cpus = currentEnvironment()['cpus'];
      final dart = currentEnvironment()['dart'];
      writeIn(temp(), 'all.jsonl', '${jsonEncode(other.toJson())}\n');
      var runs = 0;
      final output = await quiet(() => standardOutputOf(
          () => runMain(['--update=$file', '--save=$file'], () async {
                runs++;
                await body();
              })));
      expect(runs, 0);
      expect(exitCode, 1);
      expect(
          output,
          'Cannot update $file: the runs differ in dart (0.0.1 -> $dart), '
          '${cpus == '1' ? '' : 'cpus (1 -> $cpus), '}so their times are not '
          'comparable. Measure everything again, or pass --force to mix '
          'them.\n');

      exitCode = 0;
      await quiet(() =>
          runMain(['--update=$file', '--force', '--save=$file'], () async {
            runs++;
            await body();
          }));
      expect(exitCode, 0);
      // Only h was missing; g kept from the other environment.
      expect([
        for (final m in savedCells()) m.sampleMicros
      ], [
        [10],
        [20]
      ]);
    });

    test('a file that cannot be read sets exit code 1, measuring nothing',
        () async {
      var runs = 0;
      final missing = pathIn(temp(), 'missing.jsonl');
      final output = await quiet(() =>
          standardOutputOf(() => runMain(['--update=$missing'], () => runs++)));
      expect(runs, 0);
      expect(exitCode, 1);
      expect(output, startsWith('Cannot read --update=$missing: '));
    });
  });

  group('runMain rejection', () {
    for (final args in [
      ['--bogus'],
      ['--quick=1'],
      ['--out'],
      ['--format=pdf'],
      ['--threshold=abc'],
      ['--filter=('],
      ['--processes=0'],
      ['--processes=two'],
      ['--batch=200'], // removed in 0.10.0
      ['--progress=loud'],
      ['--progress=line'], // removed in 0.10.0
      ['--process-share=0'],
      ['--process-share=x'],
      ['--merge=pool'], // removed in 0.10.0
    ]) {
      test('${args.single} sets exit code 64 and does not run the body',
          () async {
        var ran = false;
        await quiet(() => runMain(args, () => ran = true));
        expect(ran, isFalse);
        expect(exitCode, 64);
      });
    }
  });
}
