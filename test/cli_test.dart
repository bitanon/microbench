// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/io.dart' hide group;
import 'package:microbench/src/benchmark.dart' show ClosureBenchmark;
import 'package:microbench/src/cli/command.dart';
import 'package:microbench/src/cli/runner.dart';
import 'package:microbench/src/run_main.dart'
    show effectiveArgs, environmentSettings;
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
