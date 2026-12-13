// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The `microbench` executable's commands: run (the default), diff and help.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart';
import 'package:microbench/src/cli/command.dart';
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
  expect(output, contains('benchmark/example_benchmark.dart'));
  expect(output, contains("benchmark('join words'"));
  expect(output, contains('dart run microbench --quick'));
}

/// One saved table of `g / r` at [micros] per run, as a line of JSON.
Future<String> savedTable(double micros) async {
  final t = await compareTable(
      columns: ['x'], suites: oneRow(micros), out: StringBuffer());
  return const JsonRenderer().render(t);
}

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
      ]) {
        expect(await command(args), (code: 0, output: microbenchUsage()));
      }
    });

    test('--version and -V print the version', () async {
      for (final args in [
        ['--version'],
        ['-V'],
        ['diff', '-V'],
      ]) {
        expect(await command(args),
            (code: 0, output: 'microbench $packageVersion'));
      }
    });

    test('the version is the one in pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: $packageVersion\n'));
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

    test('--target=all names every target', () async {
      final none = await command(['--target=all', temp().path]);
      expectStarter(none, 'No benchmark programs found in ${temp().path}');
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
  });

  test('pool says it was removed, and what to use', () async {
    expect(
        (await command(['pool', 'a.jsonl', 'b.jsonl'])).output,
        startsWith('microbench: pool was removed in 0.10.0; to pool the '
            'samples of several processes, run with --processes=N'));
  });

  group('rejection', () {
    for (final args in [
      ['--bogus'],
      ['run', '--bogus'],
      ['run', '--target=native', '.'],
      ['--proceses=3'],
      ['run', 'a', '-x'],
      ['diff', 'a'],
      ['diff', 'a', 'b', 'c'],
      ['diff', '--bogus', 'a', 'b'],
      ['diff', '--threshold=x', 'a', 'b'],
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
    });

    test('an unknown command is taken as a path', () async {
      expect(await command(['frob']),
          (code: 1, output: 'microbench: No such file or directory: frob'));
    });
  });
}
