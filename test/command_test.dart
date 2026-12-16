// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The `microbench` executable's commands: run (the default), report, diff,
// init and help.

@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart';
import 'package:microbench/src/cli/command.dart';
import 'package:microbench/src/cli/runner.dart'
    show starterBenchmark, starterPath;
import 'package:microbench/src/run_main.dart' show otherOptions, programOptions;
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

import 'io_utils.dart';
import 'utils.dart';

/// Runs the command with [args] and returns its exit code and log.
Future<({int code, String output})> command(List<String> args) async {
  final lines = <String>[];
  final code = await microbenchCommand(args, log: lines.add);
  return (code: code, output: lines.join('\n'));
}

/// The starter text the command prints when there is nothing to run.
void expectStarter(({int code, String output}) result, String message) {
  final (:code, :output) = result;
  expect(code, 1);
  expect(output, startsWith(message));
  expect(output, contains('dart run microbench init'));
  expect(output, contains('benchmark/example_benchmark.dart'));
  expect(output, contains('dart run microbench --quick'));
}

/// Runs the command with [args] in [folder], as its current folder.
Future<({int code, String output})> commandIn(
        Directory folder, List<String> args) =>
    IOOverrides.runZoned(() => command(args),
        getCurrentDirectory: () => folder);

/// One saved table of `g / r` at [micros] per run, as a line of JSON.
Future<String> savedTable(double micros) async {
  final t = await compareTable(
      columns: ['x'], suites: oneRow(micros), out: StringBuffer());
  return const JsonRenderer().render(t);
}

/// A saved run of `g / r` at [micros] per run over 1000 bytes, measured on
/// [environment]. Unlike [savedTable], its cell has no time of measuring, so
/// `diff` never takes it for a cell kept from the other run.
String savedRun(double micros, [Map<String, String> environment = const {}]) =>
    jsonEncode(Comparison(
      columns: ['x'],
      environment: environment,
      suites: [
        ComparisonSuite('g', [
          ComparisonRow('r', [fixed(micros)])
        ]),
      ],
    ).toJson());

void main() {
  final temp = tempDirPerTest();

  group('help', () {
    test('help, --help and -h print the usage', () async {
      for (final args in [
        ['help'],
        ['--help'],
        ['-h'],
        ['run', '-h'],
        ['diff', '--help'],
        ['report', '-h'],
        ['init', '--help'],
      ]) {
        expect(await command(args), (code: 0, output: microbenchUsage()));
      }
    });

    test('--version and -V print the version', () async {
      for (final args in [
        ['--version'],
        ['-V'],
        ['diff', '-V'],
        ['report', '--version'],
      ]) {
        expect(await command(args),
            (code: 0, output: 'microbench $packageVersion'));
      }
    });

    test('the version is the one in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsLinesSync();
      expect(pubspec, contains('version: $packageVersion'));
    });

    test('no line is wider than 80 columns', () {
      for (final line in microbenchUsage().split('\n')) {
        expect(line.length, lessThanOrEqualTo(80), reason: line);
      }
    });

    // The option tables of the README and the guide list every option.
    for (final doc in ['README.md', 'guides/running-benchmarks.md']) {
      test('$doc lists every option', () {
        final text = File(doc).readAsStringSync();
        for (final o in [...programOptions, ...otherOptions]) {
          final name = '--${o.name}';
          expect(
              text, contains('`${o.abbr == null ? '' : '-${o.abbr}, '}$name'),
              reason: name);
        }
      });
    }
  });

  group('run', () {
    test('is the default command', () async {
      final script = writeIn(temp(), 'ok_benchmark.dart', okScript);
      final result = await command([
        '--target=jit',
        '--out-dir=${pathIn(temp(), 'out')}',
        script,
        '--',
        'x',
      ]);
      expect(result.code, 0);
    });

    test('forwards the options and everything after --', () async {
      final script = writeIn(temp(), 'options.dart', '''
import 'dart:convert';
import 'dart:io';
void main(List<String> args) {
  final expected = ['--quick', '--filter=a b', '--verify', '--', '--custom', 'x'];
  if (jsonEncode(args) != jsonEncode(expected) ||
      Platform.environment['MICROBENCH_ARGS'] != jsonEncode(expected)) exitCode = 1;
}
''');
      // Short forms reach the program in their long form.
      final result = await command([
        '-q',
        script,
        '-t',
        'jit',
        '--out-dir',
        pathIn(temp(), 'out'),
        '-f',
        'a b',
        '--verify',
        '--',
        '--custom',
        'x'
      ]);
      expect(result.code, 0);
    });

    test('defaults to the benchmark folder', () async {
      for (final args in [
        <String>[],
        ['run']
      ]) {
        // No benchmark folder where the command runs.
        final result = await IOOverrides.runZoned(
          () => command(args),
          fseGetTypeSync: (path, followLinks) => FileSystemEntityType.notFound,
        );
        expectStarter(
            result, 'microbench: No such file or directory: benchmark');
      }
    });

    test('a folder without benchmarks prints the starter', () async {
      final none = await command(['run', '--target=jit', temp().path]);
      expectStarter(none, 'No benchmark programs found in ${temp().path}');
    });

    test('a folder of programs with other names: the hint names one', () async {
      writeIn(temp(), '_common.dart', '');
      final codec = writeIn(temp(), 'codec.dart', '');
      final (:code, :output) =
          await command(['--target=jit', '--progress=off', temp().path]);
      expect(code, 1);
      expect(output, contains('none of its\n2 Dart files'));
      expect(output, endsWith('dart run microbench $codec'));
      expect(output, isNot(contains('init')));
    });

    test('only libraries such as _common.dart: the starter', () async {
      writeIn(temp(), '_common.dart', '');
      final none = await command(['--target=jit', temp().path]);
      expectStarter(none, 'No benchmark programs found in ${temp().path}');
    });

    test('--target=all names every target', () async {
      final none = await command(['--target=all', temp().path]);
      expectStarter(none, 'No benchmark programs found in ${temp().path}');
    });
  });

  group('init', () {
    String starterIn(Directory folder) =>
        File(pathIn(folder, starterPath)).readAsStringSync();

    test('writes the starter, then the commands to run next', () async {
      writeIn(temp(), 'pubspec.yaml',
          'name: app\ndev_dependencies:\n  microbench: ^0.10.0\n');
      final (:code, :output) = await commandIn(temp(), ['init']);
      expect(code, 0);
      expect(starterIn(temp()), starterBenchmark);
      expect(output, startsWith('Wrote benchmark/example_benchmark.dart.\n'));
      expect(output, contains('dart run microbench --quick'));
      expect(output, isNot(contains('dart pub add')));
    });

    test('asks to add microbench when pubspec.yaml does not list it', () async {
      final none = await commandIn(temp(), ['init']);
      expect(none.code, 0);
      expect(none.output, contains('dart pub add dev:microbench'));

      final other = Directory(pathIn(temp(), 'other'))..createSync();
      writeIn(other, 'pubspec.yaml', 'name: microbench\n');
      expect((await commandIn(other, ['init'])).output,
          contains('dart pub add dev:microbench'));
    });

    test('writes over no file', () async {
      final mine = writeIn(temp(), starterPath, 'mine');
      final (:code, :output) = await commandIn(temp(), ['init']);
      expect(code, 1);
      expect(output,
          'microbench: init leaves an existing file alone: $starterPath');
      expect(File(mine).readAsStringSync(), 'mine');
    });

    test('takes no arguments', () async {
      final (:code, :output) = await commandIn(temp(), ['init', 'x']);
      expect(code, 64);
      expect(output, startsWith('microbench: '));
      expect(Directory(pathIn(temp(), 'benchmark')).existsSync(), isFalse);
    });
  });

  group('diff', () {
    test('exits 1 on a regression past the threshold, else 0', () async {
      final before = writeIn(temp(), 'before.json', await savedTable(10));
      final after = writeIn(temp(), 'after.json', await savedTable(12));
      expect((await command(['diff', before, after])).code, 1);
      expect(
          (await command(['diff', '--threshold=50', before, after])).code, 0);
    });

    test('--format=md or markdown: the Markdown table', () async {
      final before = writeIn(temp(), 'before.json', savedRun(10));
      final after = writeIn(temp(), 'after.json', savedRun(12));
      for (final format in ['md', 'markdown']) {
        final (:code, :output) =
            await command(['diff', '--format=$format', before, after]);
        expect(code, 1);
        expect(output.split('\n').take(3), [
          '| Benchmark | Before | After | Change | Verdict |',
          '| --- | ---: | ---: | ---: | --- |',
          '| g / r / x | 10 µs | 12 µs | +20% | regression |',
        ]);
      }
    });

    test('-o writes the file too, in the format its extension names', () async {
      final before = writeIn(temp(), 'before.json', savedRun(10));
      final after = writeIn(temp(), 'after.json', savedRun(12));
      final json = pathIn(temp(), 'out/diff.json');
      final result = await command(['diff', '-o', json, before, after]);
      expect(result.code, 1);
      final decoded = jsonDecode(result.output) as Map<String, Object?>;
      expect(decoded['threshold'], 0.05);
      expect(decoded['changes'], [
        containsPair('kind', 'regression'),
      ]);
      expect(jsonDecode(File(json).readAsStringSync()), decoded);

      final md = pathIn(temp(), 'diff.md');
      await command(['diff', '-o', md, before, after]);
      expect(File(md).readAsStringSync(), startsWith('| Benchmark |'));

      // Text for any other extension, and --format over the extension.
      final txt = pathIn(temp(), 'diff.txt');
      expect((await command(['diff', '-o', txt, before, after])).output,
          startsWith('Benchmark  '));
      expect(File(txt).readAsStringSync(), startsWith('Benchmark  '));
      await command(['diff', '--format=md', '-o', txt, before, after]);
      expect(File(txt).readAsStringSync(), startsWith('| Benchmark |'));
    });
  });

  group('report', () {
    test('writes a saved run again, as text by default', () async {
      final saved = writeIn(temp(), 'run.jsonl', savedRun(2));
      final (:code, :output) = await command(['report', saved]);
      expect(code, 0);
      expect(output, contains('  r  500 MB/s [best]'));
      expect(output, isNot(contains('Measured on')));
    });

    test('--units and --time-unit', () async {
      final saved = writeIn(temp(), 'run.jsonl', savedRun(2));
      expect((await command(['report', '--units=bits', saved])).output,
          contains('  r  4 Gbit/s [best]'));
      expect((await command(['report', '--units=iec', saved])).output,
          contains('  r  477 MiB/s [best]'));
      // The saved run is unchanged: units are never saved.
      expect(File(saved).readAsStringSync(), savedRun(2));

      final timed = writeIn(
          temp(),
          'timed.jsonl',
          jsonEncode(Comparison(
            metric: Metric.runtime,
            columns: ['x'],
            suites: [
              ComparisonSuite('g', [
                ComparisonRow('r', [fixed(2)])
              ]),
            ],
          ).toJson()));
      expect((await command(['report', timed])).output,
          contains('  r  2 µs [best]'));
      expect((await command(['report', '--time-unit=ns', timed])).output,
          contains('  r  2000 ns [best]'));
    });

    test('each -o in the format its extension names; output as the first',
        () async {
      final saved = writeIn(temp(), 'run.jsonl', await savedTable(2));
      final md = pathIn(temp(), 'out/report.md');
      final html = pathIn(temp(), 'report.html');
      final (:code, :output) =
          await command(['report', '-o', md, '-o', html, saved]);
      expect(code, 0);
      final measuredOn = '> Measured on ${describeEnvironment()}';
      expect(File(md).readAsStringSync(), contains('| g | r | '));
      expect(File(md).readAsStringSync(), endsWith('$measuredOn\n'));
      expect(File(html).readAsStringSync(), contains('<table>'));
      expect(File(html).readAsStringSync(), endsWith('$measuredOn\n'));
      expect(output, contains('| g | r | '));
      expect(output, endsWith(measuredOn));

      // --format applies to standard output and every file.
      await command(['report', '--format=text', '-o', md, saved]);
      expect(File(md).readAsStringSync(), contains('  r  500 MB/s [best]'));
    });

    test('names the machine the run was measured on, not this one', () async {
      final elsewhere = writeIn(
          temp(),
          'elsewhere.jsonl',
          savedRun(
              2, {'runtime': 'aot', 'summary': '2 logical processors; os'}));
      expect((await command(['report', '--format=md', elsewhere])).output,
          endsWith('> Measured on 2 logical processors; os'));
      // Saved by 0.9, without the line: one from what it saved.
      final old = writeIn(
          temp(),
          'old.jsonl',
          savedRun(2,
              {'runtime': 'aot', 'dart': '3.5.0', 'os': 'linux', 'cpus': '8'}));
      expect(
          (await command(['report', '--format=md', old])).output,
          endsWith(
              '> Measured on 8 logical processors; linux; Dart 3.5.0, AOT'));
    });

    test('an unknown format is a usage error', () async {
      final saved = writeIn(temp(), 'run.jsonl', savedRun(2));
      expect((await command(['report', '--format=pdf', saved])).code, 64);
    });

    test('in the formats for other tools', () async {
      final saved = writeIn(temp(), 'run.jsonl', savedRun(2));
      final csv = pathIn(temp(), 'run.csv');
      final (:code, :output) =
          await command(['report', '--format=gobench', saved]);
      expect(code, 0);
      // 1000 bytes in 2 µs.
      expect(output, endsWith('BenchmarkG/r/x 1000 2000 ns/op 500 MB/s'));
      await command(['report', '-o', csv, saved]);
      expect(File(csv).readAsStringSync().split('\n')[1],
          ',g,r,x,2000,,1000,,1,1000,0');
    });

    test('the notes of the saved run, then its machine', () async {
      final jit = writeIn(
          temp(),
          'jit.jsonl',
          savedRun(2, {
            'runtime': 'jit',
            'summary': 'linux',
            'peakRss': '1048576',
          }));
      final (:code, :output) = await command(['report', '--format=md', jit]);
      expect(code, 0);
      expect(
          output,
          endsWith('> **Note:** Ran on the JIT, as debug builds do. Release '
              'builds are compiled ahead of time and can rank code '
              'differently: measure them with dart run microbench '
              '--target=aot.\n\n> Measured on linux; peak memory 1 MiB'));
    });

    test('--fail-on-warning: exit code 1 when a table has a warning', () async {
      final fine = writeIn(temp(), 'fine.jsonl', savedRun(2));
      final busy = writeIn(
          temp(),
          'busy.jsonl',
          jsonEncode(oneColumn(null, {
            'r': const Measurement(
              runtimeMicros: 10,
              bestMicros: 5,
              worstMicros: 15,
              deviationMicros: 5,
              runs: 1000,
              samples: 1,
            )
          }).toJson()));
      expect((await command(['report', '--fail-on-warning', fine])).code, 0);
      expect((await command(['report', busy])).code, 0);
      final (:code, :output) =
          await command(['report', '--fail-on-warning', busy]);
      expect(code, 1);
      expect(output, contains('the machine was busy'));
    });
  });

  test('pool says it was removed, and what to use', () async {
    expect(
        (await command(['pool', 'a.jsonl', 'b.jsonl'])).output,
        startsWith('microbench: pool was removed in 0.10.0: --processes=N '
            'pools the samples of several processes in one run, and report '
            'writes a saved run again'));
  });

  group('rejection', () {
    for (final args in [
      ['--bogus'],
      ['run', '--bogus'],
      ['run', '--target=native', '.'],
      ['run', '--target=jit,aot', '--save=x.jsonl', '.'],
      ['--target=all', '--out=x.md', '.'],
      ['--proceses=3'],
      ['run', 'a', '-x'],
      ['diff', 'a'],
      ['diff', 'a', 'b', 'c'],
      ['diff', '--bogus', 'a', 'b'],
      ['diff', '--threshold=x', 'a', 'b'],
      ['diff', '--format=html', 'a', 'b'],
      ['report'],
      ['report', 'a', 'b'],
      ['report', '--units=bytes', 'a'],
      ['report', '--progress=off', 'a'],
      ['pool', 'a', 'b'],
    ]) {
      test('a usage error exits 64: ${args.join(' ')}', () async {
        expect((await command(args)).code, 64);
      });
    }

    test('missing files exit 1', () async {
      expect((await command(['run', pathIn(temp(), 'missing')])).code, 1);
      expect(
          (await command(['diff', pathIn(temp(), 'a'), pathIn(temp(), 'b')]))
              .code,
          1);
      expect((await command(['report', pathIn(temp(), 'a')])).code, 1);
    });

    test('only run shows the starter for a missing benchmark folder', () async {
      // benchmark/ is a folder here, which report cannot read as a file.
      final (:code, :output) = await command(['report', 'benchmark']);
      expect(code, 1);
      expect(output, isNot(contains('example_benchmark.dart')));
    });

    test('an unknown command is taken as a path', () async {
      expect(await command(['frob']),
          (code: 1, output: 'microbench: No such file or directory: frob'));
    });
  });
}
