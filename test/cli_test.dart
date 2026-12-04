// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart';
import 'package:microbench/src/benchmark.dart' show closureBenchmark;
import 'package:microbench/src/main.dart' show effectiveArgs;
import 'package:test/test.dart';

import 'utils.dart';

/// Exits with 0 when its arguments are exactly `x`, else 5.
const _okScript = '''
import 'dart:io';
void main(List<String> args) {
  exitCode = args.length == 1 && args[0] == 'x' ? 0 : 5;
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
    expect(env.keys, ['runtime', 'dart', 'time']);
    expect(env['dart'], Platform.version.split(' ').first);
  });

  test('effectiveArgs reads the define when args are empty', () {
    expect(effectiveArgs(['a'], '["b"]'), ['a']);
    expect(effectiveArgs([], '["b", 1]'), ['b', '1']);
    expect(effectiveArgs([], ''), isEmpty);
    expect(effectiveArgs([]), isEmpty);
  });

  test('closureBenchmark measures alone', () async {
    final m = await closureBenchmark('c', () => 1, size: 2).measure(single);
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
      ]) {
        var ran = false;
        exitCode = 0;
        await runMain(args, () => ran = true);
        expect(ran, isFalse, reason: '$args');
        expect(exitCode, 64, reason: '$args');
      }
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
          isA<RunStep>().having((s) => s.arguments, 'arguments',
              ['run', 'b/x_benchmark.dart', '-q']));
      final aot = planRun(r'b\x.dart', 'aot', outputDir: 'o');
      expect(aot[0].executable, dart);
      expect(aot[0].arguments.last, Platform.isWindows ? 'o/x.exe' : 'o/x');
      expect(aot[1].arguments, isEmpty);
      final js = planRun('x.dart', 'js', arguments: ['a b']);
      expect(js[0].arguments, contains('-Dmicrobench.args=["a b"]'));
      expect(js[1].toString(), 'node build/microbench/x.js');
      final wasm = planRun('x.dart', 'wasm');
      expect(wasm[0].path, 'build/microbench/x.run.mjs');
      expect(wasm[0].content, contains("'x.wasm'"));
      expect(wasm[0].executable, isEmpty);
      expect(wasm[1].arguments, contains('wasm'));
      expect(wasm[0].toString(), 'write build/microbench/x.run.mjs');
      expect(wasm[2].arguments, ['build/microbench/x.run.mjs']);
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
      write(
          'b/fail_benchmark.dart',
          'import "dart:io";\n'
              'void main() { exitCode = 3; }\n');
      final lines = <String>[];
      final code = await runBenchmarks(
        [path('b')],
        targets: ['jit'],
        arguments: ['x'],
        outputDir: path('out'),
        log: lines.add,
      );
      expect(code, 1);
      expect(lines, hasLength(3));
      expect(lines[0], contains('fail_benchmark.dart (jit)'));
      expect(lines[1], startsWith('Failed with exit code 3: '));
      expect(lines[2], contains('ok_benchmark.dart (jit)'));
    });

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
    Future<List<Object>> command(List<String> args) async {
      final lines = <String>[];
      final code = await microbenchCommand(args, log: lines.add);
      return [code, lines.join('\n')];
    }

    test('help and usage errors', () async {
      expect(await command([]), [64, microbenchUsage]);
      expect(await command(['help']), [0, microbenchUsage]);
      expect(await command(['--help']), [0, microbenchUsage]);
      expect((await command(['frob']))[0], 64);
      expect((await command(['run', '--bogus']))[0], 64);
      expect((await command(['run', '--target=native', path('.')]))[0], 64);
      expect((await command(['diff', 'a']))[0], 64);
      expect((await command(['diff', '--bogus', 'a', 'b']))[0], 64);
      expect((await command(['diff', '--threshold=x', 'a', 'b']))[0], 64);
    });

    test('missing files', () async {
      expect((await command(['run', path('missing')]))[0], 1);
      final none = await command(['run', '--target=jit', temp.path]);
      expect(none, [1, 'No benchmark programs found in ${temp.path}']);
      expect((await command(['diff', path('a'), path('b')]))[0], 1);
    });

    test('run passes options and arguments', () async {
      final script = write('ok_benchmark.dart', _okScript);
      final result = await command([
        'run',
        '--target=jit',
        '--out-dir=${path('out')}',
        script,
        '--',
        'x',
      ]);
      expect(result[0], 0);
    });

    test('run defaults to the benchmark folder', () async {
      final result = await IOOverrides.runZoned(
        () => command(['run']),
        getCurrentDirectory: () => temp,
      );
      // No benchmark folder in the temporary directory.
      expect(result[0], 1);
      expect(result[1], contains('benchmark'));
    });

    test('diff', () async {
      final before = write('before.json', '${_json(await _table(10))}\n');
      final after = write('after.json', '${_json(await _table(12))}\n');
      expect((await command(['diff', before, after]))[0], 1);
      expect((await command(['diff', '--threshold=50', before, after]))[0], 0);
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
