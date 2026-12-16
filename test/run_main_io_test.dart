// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// microbench's native features: other processes (--processes), the progress
// display, report files (--out, --save, --baseline), exit codes and
// MICROBENCH_ARGS in real programs. The web-safe options are in
// run_main_test.dart.

@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart';
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/engine.dart' show measureAll;
import 'package:microbench/src/environment.dart'
    show currentEnvironment, programZoneKey;
import 'package:microbench/src/run_main.dart'
    show
        ProgressPlatform,
        outputTerminalZoneKey,
        processShareZoneKey,
        programUsage,
        progressElsewhereZoneKey,
        progressZoneKey,
        runAgainZoneKey;
import 'package:microbench/src/suite.dart' show runDeclared;
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

import 'io_utils.dart';
import 'utils.dart';

/// A stand-in for another process that fails to start.
Future<String> failingProcess(List<String> args, int share,
        void Function(String json)? onProgress) async =>
    throw StateError('boom');

/// The notes before the trailer of a Markdown or HTML report in these
/// tests, which run on the JIT with asserts on.
final notes = const MarkdownRenderer().notes(
    Comparison(columns: const [], environment: currentEnvironment()).notes);

/// The line that ends a Markdown or HTML report of `microbench` on this
/// machine, with its peak memory as X (see [report]).
final measuredOn = '> Measured on ${describeEnvironment()}; peak memory X\n';

/// [text] with the peak memory of its trailer, which varies, as X.
String report(String text) =>
    text.replaceAll(RegExp(r'peak memory [0-9.]+ [A-Za-z]+'), 'peak memory X');

/// Runs [script] with `dart run` and [environment].
Future<ProcessResult> dartRun(String script, Map<String, String> environment) =>
    Process.run(Platform.resolvedExecutable, ['run', script],
        environment: environment);

void main() {
  final temp = tempDirPerTest();

  group('MICROBENCH_ARGS in a plain main', () {
    final dir = buildDirPerTest('plain_');
    const args = '["--quick", "--format=md", "--filter=kept"]';

    test('reaches benchmark and suite', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'package:microbench/microbench.dart';

void main() {
  suite('g', () {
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

    test('reaches compareTable and the settings', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'dart:io';

import 'package:microbench/microbench.dart';

Future<void> main() async {
  print('quick: \${RunSettings.current.options == MeasureOptions.quick}');
  await compareTable(
    columns: ['Rate'],
    metric: Metric.rate,
    suites: {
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
      expect(savedCell(save).samples, MeasureOptions.quick.samples);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('MICROBENCH_COMMIT names the commit measured', () async {
      final script = writeIn(dir(), 'plain.dart', '''
import 'package:microbench/microbench.dart';

void main() => benchmark('plain', () => 1);
''');
      final save = pathIn(dir(), 'plain.jsonl');
      final result = await dartRun(script, {
        'MICROBENCH_ARGS': jsonEncode(['--quick', '--save=$save']),
        'MICROBENCH_COMMIT': 'abc123+dirty',
      });
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final [table] = Comparison.parseAll(File(save).readAsStringSync());
      expect(table.environment['commit'], 'abc123+dirty');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('--processes in real processes', () {
    final dir = buildDirPerTest('processes_');

    // The other process checks the arguments it gets: report options left
    // out, measuring in one process, --save before the program's own ones;
    // and its share of the measurement.
    const program = '''
import 'dart:convert';
import 'dart:io';
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--processes=1')) {
    final save = args.firstWhere((a) => a.startsWith('--save='));
    final expected = ['--quick', '--filter=kept', '--processes=1',
        '--format=json', save, '--', 'own'];
    final share = Platform.environment['MICROBENCH_PROCESS_SHARE'];
    if (jsonEncode(args) != jsonEncode(expected) || share != '2') {
      stderr.write('got \$args, share \$share');
      exitCode = 5;
      return;
    }
    if (Platform.environment['FAIL_OTHER'] == '1') {
      exitCode = 3;
      return;
    }
  }
  await microbench(args, () {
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
      expect(m.samples, MeasureOptions.quick.samples);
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
      final shares = <int>[];
      final save = pathIn(temp(), 'in_process.jsonl');
      Future<String> other(List<String> args, int share,
          void Function(String json)? onProgress) async {
        calls.add(args);
        shares.add(share);
        final table = oneColumn('T', {
          'r': Measurement.fromSamples([100, 200], runs: 2)
        });
        return '${jsonEncode(table.toJson())}\n';
      }

      await quiet(() => runZoned(
            () => microbench([
              '--quick',
              '--processes=3',
              '--save=$save',
              '--format=md',
              '--threshold=9',
              '--',
              'own',
            ], () async {
              await compareTable(
                title: 'T',
                columns: ['x'],
                suites: {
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
        '--',
        'own',
      ]);
      expect(shares, [3, 3]);
      // This process measures its third too.
      expect(fixedRow.lastOptions!.samples, 4);
      expect(fixedRow.lastOptions!.rounds, 2);
      final m = savedCell(save);
      // This process's sample first, then each other process's.
      expect(m.sampleMicros, [1, 100, 200, 100, 200]);
      expect(m.runs, 5);
    });

    test('saves the most memory any process held', () async {
      final save = pathIn(temp(), 'peak.jsonl');
      Future<String> other(List<String> args, int share,
          void Function(String json)? onProgress) async {
        final table = oneColumn('T', {
          'r': Measurement.fromSamples([100, 200], runs: 2)
        });
        // More than this process holds, so it is the largest.
        return '${jsonEncode(table.toJson())}\n#microbench:peak 1099511627776\n';
      }

      await quiet(() => runZoned(
            () => microbench(
                ['--quick', '--processes=2', '--save=$save'],
                () => compareTable(title: 'T', columns: [
                      'x'
                    ], suites: {
                      'g': (_) => [
                            FixedBenchmark('r', Measurement.fromSamples([1]))
                          ]
                    })),
            zoneValues: {runAgainZoneKey: other},
          ));
      final saved = Comparison.parseAll(File(save).readAsStringSync());
      expect(saved.last.environment['peakRss'], '1099511627776');
    });

    test('a process of another\'s --processes sends its peak memory', () async {
      final out = StringBuffer();
      await quiet(() => runZoned(
          () => RunSettings(out: out).apply(() => microbench(
              ['--quick', '--progress=off', '--format=json'],
              () => compareTable(columns: ['x'], suites: oneRow(1)))),
          zoneValues: {processShareZoneKey: '2'}));
      final lines = const LineSplitter().convert(out.toString());
      expect(lines, hasLength(2));
      expect(jsonDecode(lines.first), isA<Map<String, Object?>>());
      expect(lines.last, matches(RegExp(r'^#microbench:peak [1-9][0-9]*$')));
      // The process that started it saves the peak, and writes the notes.
      expect(lines.first, isNot(contains('peakRss')));
    });

    test('a failing process stops before measuring, exit code 1', () async {
      var runs = 0;
      await quiet(() => runZoned(
            () => microbench(['--processes=2'], () => runs++),
            zoneValues: {runAgainZoneKey: failingProcess},
          ));
      // Only to count its cells, before the other process.
      expect(runs, 1);
      expect(exitCode, 1);
    });

    test('MICROBENCH_PROCESS_SHARE measures a share of the samples', () async {
      MeasureOptions? seen;
      Future<void> share(String share, List<String> args) =>
          quiet(() => runZoned(
              () => microbench(args, () => seen = RunSettings.current.options),
              zoneValues: {processShareZoneKey: share}));
      await share('2', ['--quick', '--progress=off']);
      expect(seen!.samples, 6);
      // Without a preset, a share of the standard options.
      await share('4', ['--progress=off']);
      expect(seen!.samples, 10);
      // Not a whole number of at least 1: a usage error.
      for (final bad in ['0', 'x']) {
        exitCode = 0;
        seen = null;
        await share(bad, ['--quick']);
        expect(seen, isNull);
        expect(exitCode, 64);
      }
      exitCode = 0;
      await quiet(() => microbench(
          ['--progress=off'], () => seen = RunSettings.current.options));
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
    Future<String> child(List<String> args, int share,
        void Function(String json)? onProgress) async {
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
    Future<void> body() => compareTable(columns: [
          'x'
        ], suites: {
          'g': (_) => [ClosureBenchmark('r', () => 1)],
        }).then((_) => RunSettings.current.out!
          ..writeln('note')
          ..writeAll([1, 2], ',')
          ..writeCharCode(0x21));

    test('rich: a panel on standard error, tables untouched', () async {
      final progress = StringBuffer();
      final out = StringBuffer();
      await quiet(() => runZoned(
            () => RunSettings(out: out).apply(() =>
                microbench(['--quick', '--processes=2', '--format=md'], body)),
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
      expect(report(out.toString()), endsWith('note\n1,2!$notes$measuredOn'));
    });

    group('drawn as in another isolate', () {
      Future<void> run(List<String> args, StringBuffer progress,
              {StringSink? out}) =>
          runZoned(
            () => (out == null ? RunSettings.current : RunSettings(out: out))
                .apply(() => microbench(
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
        expect(report(File(path).readAsStringSync()),
            endsWith('note\n1,2!$notes$measuredOn'));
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
            () => RunSettings(out: StringBuffer()).apply(() => microbench(
                  ['--progress=rich'],
                  () => compareTable(columns: ['x'], suites: oneRow(1)),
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
      /// The one-line progress of `microbench` with [args] and [body], on a
      /// terminal too short for the panel, whose prints go to [onPrint].
      Future<String> lineProgress(
        List<String> args,
        FutureOr<void> Function() body, [
        void Function(String line)? onPrint,
      ]) async {
        final progress = StringBuffer();
        await quiet(() => runZoned(
              () => RunSettings(out: StringBuffer())
                  .apply(() => microbench(['--progress=rich', ...args], body)),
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
          await compareTable(columns: [
            'x',
            'y'
          ], suites: {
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
          await compareTable(columns: ['x'], suites: oneRow(1));
        });
        // Known only once the process ends.
        expect(text, startsWith('cell 1  '));
        expect(text, contains('\rcell 1 g / x'));
      });

      test('a sync benchmark measured on its own is measured once', () async {
        var setups = 0;
        final text = await lineProgress([], () async {
          SyncBenchmark.from('m', () => 1, setup: () => setups++)
              .measureSync(single);
          await compareTable(columns: ['x'], suites: oneRow(1));
        });
        expect(setups, 1);
        expect(text, startsWith('cell 1  '));
      });

      test('with --update, counts only the suites measured again', () async {
        final file = pathIn(temp(), 'counted.jsonl');
        Future<void> body() => compareTable(
            title: 'T',
            columns: ['x', 'y'],
            suites: {...oneRow(1), 'h': oneRow(1)['g']!});
        await quiet(() => microbench(['--save=$file'], body));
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
          await compareTable(columns: ['x'], suites: oneRow(1));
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
              () => RunSettings(out: StringBuffer()).apply(() => microbench(
                    ['--progress=$flag', '--statistic=median'],
                    () => compareTable(columns: ['x'], suites: oneRow(1)),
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
            () => RunSettings(out: StringBuffer()).apply(() => microbench(
                  ['--processes=1', '--format=json'],
                  () => compareTable(columns: ['x'], suites: oneRow(1)),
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
            () => microbench(['--processes=2'], () {}),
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
    test('--list writes no file', () async {
      final saved = pathIn(temp(), 'run.jsonl');
      final report = pathIn(temp(), 'report.md');
      final out = StringBuffer();
      await quiet(() => RunSettings(out: out).apply(() => microbench(
          ['--list', '--save=$saved', '-o', report, '--format=md'],
          () => compareTable(title: 'T', columns: ['x'], suites: oneRow(1)))));
      expect(out.toString(), 'T / g / r\n');
      expect(File(saved).existsSync(), isFalse);
      expect(File(report).existsSync(), isFalse);
    });

    for (final (ext, start, end) in [
      ('md', '### T', '|\n\n$notes$measuredOn'),
      ('html', '<table>', '</table>\n\n$notes$measuredOn'),
      ('htm', '<table>', '</table>\n\n$notes$measuredOn'),
      ('json', '{', '}\n'),
      ('jsonl', '{', '}\n'),
      ('txt', 'T\n=', '\n\n'),
      ('CSV', 'title,suite,row,column,', '\nT,g,r,x,1000,,1000,,1,1000,0\n'),
    ]) {
      test('--out=report.$ext writes that format', () async {
        final out = pathIn(temp(), 'report.$ext');
        await quiet(() => microbench(['--out=$out'],
            () => compareTable(title: 'T', columns: ['x'], suites: oneRow(1))));
        final text = report(File(out).readAsStringSync());
        expect(
            text, ext.startsWith('htm') ? contains(start) : startsWith(start));
        expect(text, endsWith(end));
      });
    }

    test('-o repeats: each file in the format its extension names', () async {
      final md = pathIn(temp(), 'a.md');
      final json = pathIn(temp(), 'b.json');
      final html = pathIn(temp(), 'c.html');
      final output = await quiet(() => standardOutputOf(() => microbench(
          ['-o', md, '-o', json, '--out=$html'],
          () => compareTable(title: 'T', columns: ['x'], suites: oneRow(1)))));
      // The first streams, echoed to standard output.
      expect(File(md).readAsStringSync(), startsWith('### T'));
      expect(report(File(md).readAsStringSync()), endsWith(measuredOn));
      expect(output, File(md).readAsStringSync());
      // The others are written when the run ends.
      expect(
          Comparison.parseAll(File(json).readAsStringSync()).single.title, 'T');
      expect(File(html).readAsStringSync(), contains('<table>'));
      expect(report(File(html).readAsStringSync()), endsWith(measuredOn));
    });

    test('--format applies to every -o', () async {
      final a = pathIn(temp(), 'a.md');
      final b = pathIn(temp(), 'b.html');
      await quiet(() => microbench(['--format=json', '-o', a, '-o', b],
          () => compareTable(title: 'T', columns: ['x'], suites: oneRow(1))));
      for (final file in [a, b]) {
        expect(Comparison.parseAll(File(file).readAsStringSync()).single.title,
            'T');
      }
    });

    test('the machine follows the last table only, once', () async {
      final out = StringBuffer();
      await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['--format=md'],
            () async {
              await compareTable(columns: ['x'], suites: oneRow(1));
              await compareTable(columns: ['x'], suites: oneRow(2));
            },
          )));
      expect(report(out.toString()), endsWith('|\n\n$notes$measuredOn'));
      expect('Measured on'.allMatches(out.toString()), hasLength(1));
    });

    test('nothing names the machine without a chosen format, or a table',
        () async {
      final out = StringBuffer();
      await quiet(() => RunSettings(out: out).apply(() => microbench(
            [],
            () => compareTable(columns: ['x'], suites: oneRow(1)),
          )));
      // Text by default, which names no machine.
      expect(out.toString(), startsWith('g '));
      expect(out.toString(), isNot(contains('Measured on')));
      out.clear();
      await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['--format=md'],
            () => RunSettings.current.out!.write('no benchmarks\n'),
          )));
      expect(out.toString(), 'no benchmarks\n');
    });

    test('--out and --format reach a renderer of RunSettings.formats',
        () async {
      const tsv = TsvRenderer();
      final file = pathIn(temp(), 'custom/report.tsv');
      await quiet(
          () => const RunSettings(formats: {'tsv': tsv}).apply(() => microbench(
                ['--out=$file'],
                () => compareTable(columns: ['x'], suites: oneRow(1)),
              )));
      expect(File(file).readAsStringSync(), startsWith('suite\trow\tcolumn\n'));
      final out = StringBuffer();
      await quiet(() =>
          RunSettings(formats: {'tsv': tsv}, out: out).apply(() => microbench(
                ['--format=tsv'],
                () => compareTable(columns: ['x'], suites: oneRow(1)),
              )));
      expect(out.toString(), startsWith('suite\trow\tcolumn\n'));
    });

    group('--fail-on-warning', () {
      Map<String, List<Benchmark> Function(int)> busy() => {
            'g': (_) => [
                  FixedBenchmark(
                      'r',
                      const Measurement(
                        runtimeMicros: 10,
                        bestMicros: 5,
                        worstMicros: 15,
                        deviationMicros: 5,
                        runs: 1000,
                        samples: 1,
                      ))
                ],
          };

      test('exit code 1 when a table has a warning', () async {
        final out = StringBuffer();
        await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['--fail-on-warning'],
            () => compareTable(columns: ['x'], suites: busy()))));
        expect(exitCode, 1);
        expect(out.toString(), contains('the machine was busy'));
      });

      test('a warning alone does not fail the run', () async {
        await quiet(() =>
            microbench([], () => compareTable(columns: ['x'], suites: busy())));
        expect(exitCode, 0);
      });

      test('notes never fail the run', () async {
        final out = StringBuffer();
        await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['--fail-on-warning'],
            () => compareTable(columns: ['x'], suites: oneRow(10)))));
        expect(exitCode, 0);
        // These tests run on the JIT, which a note names.
        expect(out.toString(), contains('Note: Ran on the JIT'));
      });
    });

    test('--save, then --baseline: exit 0 unchanged, 1 on a regression',
        () async {
      final saved = pathIn(temp(), 'results/base.jsonl');
      await quiet(() => microbench(['--save=$saved'],
          () => compareTable(columns: ['x'], suites: oneRow(10))));
      expect(Comparison.parseAll(File(saved).readAsStringSync()), hasLength(1));

      final out = pathIn(temp(), 'same.txt');
      await quiet(() => microbench(['--baseline=$saved', '--out=$out'],
          () => compareTable(columns: ['x'], suites: oneRow(10))));
      expect(exitCode, 0);
      expect(File(out).readAsStringSync(), contains('Compared with $saved:'));

      await quiet(() => microbench(
          ['--baseline=$saved', '--threshold=10', '--out=$out'],
          () => compareTable(columns: ['x'], suites: oneRow(20))));
      expect(exitCode, 1);
      expect(File(out).readAsStringSync(), contains('regression'));
    });

    test(
        'declared suites without microbench: rich on a terminal, plain '
        'elsewhere', () async {
      /// What [body] writes to standard output on a terminal of 120
      /// columns that shows colors.
      Future<String> onTerminal(Future<void> Function() body) =>
          standardOutputOf(() => runZoned(body, zoneValues: {
                outputTerminalZoneKey: (
                  terminal: true,
                  ansi: true,
                  columns: 120,
                  term: 'xterm',
                  ci: false,
                  color: true,
                ),
              }));

      /// Declares one benchmark and runs it with [settings], which tables go
      /// to standard output when they name no sink.
      Future<void> declared([RunSettings settings = const RunSettings()]) =>
          RunSettings(
            options: single,
            out: settings.out,
            renderer: settings.renderer,
          ).apply(() {
            benchmark('r', () => 1);
            return runDeclared();
          });

      expect(await onTerminal(declared), contains('\x1b[90m╭'));
      // With a format picked, written elsewhere or not on a terminal, as
      // here, they stay plain.
      final picked = await onTerminal(
          () => declared(const RunSettings(renderer: TextRenderer())));
      expect(picked, isNotEmpty);
      expect(picked, isNot(contains('╭')));
      final out = StringBuffer();
      expect(await onTerminal(() => declared(RunSettings(out: out))), '');
      expect(out.toString(), isNotEmpty);
      expect(out.toString(), isNot(contains('╭')));
      final plain = await standardOutputOf(declared);
      expect(plain, isNotEmpty);
      expect(plain, isNot(contains('╭')));
    });

    test('--baseline follows a Markdown report in Markdown', () async {
      final saved = pathIn(temp(), 'base.jsonl');
      Future<void> table() => compareTable(columns: ['x'], suites: oneRow(10));
      await quiet(() => microbench(['--save=$saved'], table));
      final out = pathIn(temp(), 'report.md');
      await quiet(() => microbench(['--baseline=$saved', '--out=$out'], table));
      expect(exitCode, 0);
      final report = File(out).readAsStringSync();
      expect(report, contains('Compared with `$saved`:'));
      expect(report, contains('| --- | ---: | ---: | ---: | --- |'));
    });

    test(
        '--baseline leaves a JSON or CSV report whole, with the comparison on '
        'standard error', () async {
      final saved = pathIn(temp(), 'base.jsonl');
      Future<void> table() => compareTable(columns: ['x'], suites: oneRow(10));
      await quiet(() => microbench(['--save=$saved'], table));

      final json = pathIn(temp(), 'report.json');
      final toFile = await outputOf(() => microbench(
          ['--baseline=$saved', '--threshold=10', '--out=$json'],
          () => compareTable(columns: ['x'], suites: oneRow(20))));
      expect(exitCode, 1);
      // Every line of the file and of its echo is a table.
      expect(Comparison.parseAll(File(json).readAsStringSync()), hasLength(1));
      expect(Comparison.parseAll(toFile.out), hasLength(1));
      expect(toFile.error, contains('Compared with $saved:'));
      expect(toFile.error, contains('1 regression'));

      exitCode = 0;
      final shown = await outputOf(
          () => microbench(['--baseline=$saved', '--format=csv'], table));
      expect(exitCode, 0);
      expect(shown.out, isNot(contains('Compared with')));
      expect(shown.out, startsWith('title,suite,row,column,'));
      expect(shown.error, contains('Compared with $saved:'));
      expect(shown.error, contains('1 unchanged'));
    });

    test('--save and --baseline of one file compare with what it held',
        () async {
      final file = pathIn(temp(), 'same.jsonl');
      await quiet(() => microbench(['--save=$file'],
          () => compareTable(columns: ['x'], suites: oneRow(10))));
      await quiet(() => microbench(['--save=$file', '--baseline=$file'],
          () => compareTable(columns: ['x'], suites: oneRow(20))));
      expect(exitCode, 1);
      expect(savedCell(file).runtimeMicros, 20);
    });

    /// The text of [run] with `--baseline=FILE --out=...`, where FILE holds
    /// [saved], as program [program] when given.
    Future<String> comparedWith(List<Comparison> saved, String? program,
        Future<void> Function() run) async {
      final file = writeIn(temp(), 'all.jsonl',
          [for (final t in saved) '${jsonEncode(t.toJson())}\n'].join());
      final out = pathIn(temp(), 'compared.txt');
      await quiet(() => runZoned(
            () => microbench(['--baseline=$file', '--out=$out'], run),
            zoneValues: {if (program != null) programZoneKey: program},
          ));
      return File(out).readAsStringSync();
    }

    test("--baseline compares with the program's own tables of the file",
        () async {
      // Untitled, as suite() declares them: only the program tells them
      // apart.
      Comparison saved(String program, String suite) => Comparison(
            columns: ['x'],
            environment: {...currentEnvironment(), 'program': program},
            suites: [
              ComparisonSuite(suite, [
                ComparisonRow('r', [fixed(10)])
              ]),
            ],
          );
      final text = await comparedWith(
          [saved('a.dart', 'other'), saved('b.dart', 'g')],
          'b.dart',
          () => compareTable(columns: ['x'], suites: oneRow(10)));
      expect(text, contains('g / r / x'));
      expect(text, contains('\n1 unchanged\n'));
      expect(text, isNot(contains('other')));
    });

    test('--baseline without program names: the tables of its titles',
        () async {
      final text = await comparedWith([
        oneColumn('A', {'r': fixed(10)}),
        oneColumn('B', {'r': fixed(10)}),
      ], null,
          () => compareTable(title: 'B', columns: ['x'], suites: oneRow(10)));
      expect(text, contains('B / g / r / x'));
      expect(text, contains('\n1 unchanged\n'));
      expect(text, isNot(contains('A / g')));
    });
  });

  group('--update', () {
    late String file;
    var micros = 10.0;

    /// A header line, then table T: suites g and h of one row r, each
    /// measuring [micros] per run.
    Future<void> body() async {
      RunSettings.current.out!.write('# Header\n\n');
      await compareTable(title: 'T', columns: [
        'x'
      ], suites: {
        for (final g in ['g', 'h'])
          g: (_) => [
                FixedBenchmark('r', Measurement.fromSamples([micros]))
              ],
      });
    }

    List<Measurement> savedCells() => [
          for (final g in Comparison.parseAll(File(file).readAsStringSync())
              .single
              .suites)
            g.rows.single.cells.single!,
        ];

    setUp(() async {
      file = pathIn(temp(), 'all.jsonl');
      micros = 10;
      await quiet(() => microbench(['--save=$file'], body));
      micros = 20;
      // The clock can stand still for a tick (15.6 ms on Windows): wait
      // until it moves, so a cell measured again is newer than the saved
      // one, as it always is in a real run.
      final saved = DateTime.now();
      while (!DateTime.now().isAfter(saved)) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });

    test('saves to the file it updates when --save is not given', () async {
      await quiet(
          () => microbench(['--update=$file', '--filter=^T / h'], body));
      expect(exitCode, 0);
      expect([
        for (final m in savedCells()) m.sampleMicros
      ], [
        [10],
        [20]
      ]);
    });

    test('measures what --filter matches, and writes the whole report',
        () async {
      final [g, _] = savedCells();
      final out = pathIn(temp(), 'report.md');
      await quiet(() => microbench(
          ['--update=$file', '--filter=^T / h', '--save=$file', '--out=$out'],
          body));
      expect(exitCode, 0);
      final [keptG, newH] = savedCells();
      expect(keptG.sampleMicros, [10]);
      expect(keptG.measuredAt, g.measuredAt);
      expect(newH.sampleMicros, [20]);
      expect(newH.measuredAt!.isAfter(g.measuredAt!), true);
      final table = Comparison.parseAll(File(file).readAsStringSync()).single;
      expect(
          report(File(out).readAsStringSync()),
          '# Header\n\n${const MarkdownRenderer().render(table)}'
          '$notes$measuredOn');
    });

    test('--baseline of the same file compares with what it held', () async {
      final out = pathIn(temp(), 'compared.txt');
      await quiet(() => microbench([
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

    test('the other processes measure the same suites, and this one merges',
        () async {
      final calls = <List<String>>[];
      Future<String> other(List<String> args, int share,
          void Function(String json)? onProgress) async {
        calls.add(args);
        final table = Comparison(title: 'T', columns: [
          'x'
        ], suites: [
          ComparisonSuite('h', [
            ComparisonRow('r', [
              Measurement.fromSamples([100])
            ]),
          ]),
        ]);
        return '${jsonEncode(table.toJson())}\n';
      }

      await quiet(() => runZoned(
            () => microbench([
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
        suites: [
          ComparisonSuite('g', [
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
          () => microbench(['--update=$file', '--save=$file'], () async {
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
          microbench(['--update=$file', '--force', '--save=$file'], () async {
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

    test('refuses a file saved before 0.10, unless --force', () async {
      final legacy = Comparison(
        title: 'T',
        columns: ['x'],
        environment: {...currentEnvironment()}..remove('microbench'),
        suites: [
          ComparisonSuite('g', [
            ComparisonRow('r', [
              Measurement.fromSamples([10])
            ]),
          ]),
        ],
      );
      writeIn(temp(), 'all.jsonl', '${jsonEncode(legacy.toJson())}\n');
      final output = await quiet(
          () => standardOutputOf(() => microbench(['--update=$file'], body)));
      expect(exitCode, 1);
      expect(
          output,
          contains('the runs differ in microbench (0.9 or older -> '
              '${majorMinor(packageVersion)})'));
      exitCode = 0;
    });

    /// Table T, suite g, row r of 1 µs, saved by [program] when given.
    Comparison other(String? program) => Comparison(
          title: 'T',
          columns: ['x'],
          environment: {
            ...currentEnvironment(),
            if (program != null) 'program': program,
          },
          suites: [
            ComparisonSuite('g', [
              ComparisonRow('r', [fixed(1)])
            ]),
          ],
        );

    test("uses and replaces only the program's own tables of the file",
        () async {
      final mine = Comparison.parseAll(File(file).readAsStringSync()).single;
      final named = Comparison(
        title: mine.title,
        columns: mine.columns,
        metric: mine.metric,
        environment: {...mine.environment, 'program': 'b.dart'},
        suites: mine.suites,
      );
      // Programs a and c saved a table T too, with other cells.
      writeIn(
          temp(),
          'all.jsonl',
          [
            for (final t in [other('a.dart'), named, other('c.dart')])
              '${jsonEncode(t.toJson())}\n',
          ].join());
      await quiet(() => runZoned(
            () => microbench(['--update=$file', '--filter=^T / h'], body),
            zoneValues: {programZoneKey: 'b.dart'},
          ));
      expect(exitCode, 0);
      final saved = Comparison.parseAll(File(file).readAsStringSync());
      expect([for (final t in saved) t.environment['program']],
          ['a.dart', 'b.dart', 'c.dart']);
      // g kept from this program's table, not from a's.
      expect([
        for (final g in saved[1].suites)
          g.rows.single.cells.single!.sampleMicros
      ], [
        [10],
        [20]
      ]);
      expect(saved[0].suites.single.rows.single.cells.single!.runtimeMicros, 1);
    });

    test("refuses a file whose other programs' tables are from elsewhere",
        () async {
      // The file has none of b's tables yet, but it saves a's with them.
      final elsewhere = Comparison(
          title: 'A',
          columns: ['x'],
          environment: {
            ...other('a.dart').environment,
            'dart': '0.0.1',
          },
          suites: other(null).suites);
      writeIn(temp(), 'all.jsonl', '${jsonEncode(elsewhere.toJson())}\n');
      var runs = 0;
      final output = await quiet(() => standardOutputOf(() => runZoned(
            () => microbench(['--update=$file'], () async {
              runs++;
              await body();
            }),
            zoneValues: {programZoneKey: 'b.dart'},
          )));
      expect(runs, 0);
      expect(exitCode, 1);
      expect(output, contains('the runs differ in dart (0.0.1 -> '));
    });

    test('without a name, refuses a file of several programs', () async {
      final before = [
        for (final p in ['a.dart', 'b.dart'])
          '${jsonEncode(other(p).toJson())}\n'
      ].join();
      writeIn(temp(), 'all.jsonl', before);
      var runs = 0;
      final output = await quiet(() => standardOutputOf(() => microbench(
            ['--update=$file', '--force'],
            () async {
              runs++;
              await body();
            },
          )));
      expect(runs, 0);
      expect(exitCode, 1);
      expect(
          output,
          contains('Cannot update $file: it holds the tables of several '
              'programs, and this one has no name to find its own. Update it '
              'through the runner: dart run microbench --update=$file '
              'PROGRAM'));
      expect(File(file).readAsStringSync(), before);
    });

    test('without a name, updates a file of one named program', () async {
      writeIn(temp(), 'all.jsonl', '${jsonEncode(other('a.dart').toJson())}\n');
      await quiet(() => microbench(['--update=$file'], body));
      expect(exitCode, 0);
      // The table of the same title was this program's.
      final saved = Comparison.parseAll(File(file).readAsStringSync()).single;
      expect(saved.environment['program'], isNull);
      expect(saved.suites.map((g) => g.name), ['g', 'h']);
    });

    test('without program names: keeps the tables of other titles', () async {
      final mine = File(file).readAsStringSync();
      final a = Comparison(
          title: 'A',
          columns: ['x'],
          environment: currentEnvironment(),
          suites: other(null).suites);
      writeIn(temp(), 'all.jsonl', '${jsonEncode(a.toJson())}\n$mine');
      await quiet(
          () => microbench(['--update=$file', '--filter=^T / h'], body));
      expect(exitCode, 0);
      final saved = Comparison.parseAll(File(file).readAsStringSync());
      expect([for (final t in saved) t.title], ['A', 'T']);
      expect([
        for (final g in saved[1].suites)
          g.rows.single.cells.single!.sampleMicros
      ], [
        [10],
        [20]
      ]);
    });

    test('a file that cannot be read sets exit code 1, measuring nothing',
        () async {
      var runs = 0;
      final missing = pathIn(temp(), 'missing.jsonl');
      final output = await quiet(() => standardOutputOf(
          () => microbench(['--update=$missing'], () => runs++)));
      expect(runs, 0);
      expect(exitCode, 1);
      expect(output, startsWith('Cannot read --update=$missing: '));
    });
  });

  group('microbench rejection', () {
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
      ['--process-share=2'], // an environment variable since 0.10.0
      ['--samples=0'],
      ['--warmup=x'],
      ['--units=bytes'],
      ['--time-unit=min'],
      ['-x'],
      ['stray'],
      ['--merge=pool'], // removed in 0.10.0
    ]) {
      test('${args.single} sets exit code 64 and does not run the body',
          () async {
        var ran = false;
        await quiet(() => microbench(args, () => ran = true));
        expect(ran, isFalse);
        expect(exitCode, 64);
      });
    }

    test('names the problem, a close option, then the usage', () async {
      final output = await quiet(
          () => standardOutputOf(() => microbench(['--proceses=3'], () {})));
      expect(
          output,
          'microbench: unknown option --proceses; did you mean --processes?'
          '\n\n${programUsage()}');
    });

    test('a value that is not a number names it', () async {
      final output = await quiet(
          () => standardOutputOf(() => microbench(['--samples=0'], () {})));
      expect(output, startsWith('microbench: invalid --samples: 0\n\n'));
    });
  });

  test('--version and -V print the version', () async {
    for (final flag in ['--version', '-V']) {
      final output =
          await quiet(() => standardOutputOf(() => microbench([flag], () {})));
      expect(output, 'microbench $packageVersion\n');
    }
  });
}
