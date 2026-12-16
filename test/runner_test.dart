// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The runner behind the `microbench` executable: what it plans for each
// target, which files it finds, and how it runs them.

@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:microbench/microbench.dart'
    show
        Comparison,
        ComparisonRow,
        ComparisonSuite,
        Measurement,
        RichRenderer,
        Statistic;
import 'package:microbench/src/args.dart';
import 'package:microbench/src/cli/runner.dart';
import 'package:microbench/src/frames.dart';
import 'package:microbench/src/progress.dart';
import 'package:microbench/src/run_main.dart'
    show otherOptions, outputTerminalZoneKey, programOptions;
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

import 'io_utils.dart';
import 'utils.dart';

/// Whether `node` runs here, for the tests of the web targets.
final _hasNode = () {
  try {
    return Process.runSync('node', const ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

/// [args] parsed as a program's options.
ParsedArgs _options(List<String> args) =>
    parseArgs(args, const [...programOptions, ...otherOptions]);

/// A table titled `T` with one cell, `g / r` in column `x`, of [cell].
Comparison _table(Measurement cell) => Comparison(
      title: 'T',
      columns: ['x'],
      suites: [
        ComparisonSuite('g', [
          ComparisonRow('r', [cell]),
        ]),
      ],
    );

void main() {
  final temp = tempDirPerTest();

  group('starterBenchmark', () {
    // Under build/, so the program resolves package:microbench.
    final build = buildDirPerTest('starter_');

    test('runs: the program microbench init writes', () async {
      final script =
          writeIn(build(), 'example_benchmark.dart', starterBenchmark);
      final lines = <String>[];
      final code = await runBenchmarks([script],
          targets: ['jit'],
          arguments: ['--quick', '--samples=2', '--progress=off'],
          outputDir: pathIn(build(), 'out'),
          log: lines.add);
      expect(code, 0, reason: lines.join('\n'));
    });
  });

  group('planRun', () {
    test('jit: dart run with the arguments', () {
      expect(
          planRun('b/x_benchmark.dart', 'jit', arguments: ['-q']).single,
          isA<RunCommand>().having((s) => s.arguments, 'arguments', [
            'run',
            'b/x_benchmark.dart',
            '-q'
          ]).having((s) => s.files, 'files', isNull));
    });

    test('aot: compile to an executable in the output folder, then run it', () {
      final aot =
          planRun(r'b\x.dart', 'aot', outputDir: 'o').cast<RunCommand>();
      expect(aot[0].executable, Platform.resolvedExecutable);
      expect(aot[0].arguments.last, Platform.isWindows ? 'o/x.exe' : 'o/x');
      expect(aot[1].arguments, isEmpty);
      expect(aot.map((s) => s.files), everyElement(isNull));
    });

    test('js: a runner with `self`, dart2js with the args define, node', () {
      final [runner as WriteFile, compile as RunCommand, node] =
          planRun('x.dart', 'js', arguments: ['a b']);
      expect(runner.path, 'build/microbench/x.run.cjs');
      // dart2js output needs the browser's `self` for its timers, and a
      // `window` for a Stopwatch finer than Date.now()'s 1 ms.
      expect(runner.content, startsWith('globalThis.self = globalThis;'));
      expect(runner.content, contains('globalThis.window = globalThis;'));
      expect(runner.content, contains("require('./x.js')"));
      expect(compile.arguments, contains('-Dmicrobench.args=["a b"]'));
      expect(compile.arguments.where((a) => a.contains('microbench.commit')),
          isEmpty);
      expect(node.toString(), 'node build/microbench/x.run.cjs');
      // Not a program's options: it may write no file.
      expect((node as RunCommand).files, isEmpty);
    });

    test('wasm: a module runner, dart2wasm, node', () {
      final [runner as WriteFile, compile as RunCommand, node] =
          planRun('x.dart', 'wasm');
      expect(runner.path, 'build/microbench/x.run.mjs');
      expect(runner.content, contains("'x.wasm'"));
      expect(runner.toString(), 'write build/microbench/x.run.mjs');
      expect(compile.arguments, contains('wasm'));
      expect((node as RunCommand).arguments, ['build/microbench/x.run.mjs']);
      expect(compile.files, isNull);
      expect(node.files, isEmpty);
    });

    test('js and wasm: the commit and the program as defines', () {
      for (final target in ['js', 'wasm']) {
        final compile = planRun('x.dart', target,
            commit: 'abc+dirty', program: 'b/x.dart')[1] as RunCommand;
        expect(compile.arguments, contains('-Dmicrobench.commit=abc+dirty'));
        expect(compile.arguments, contains('-Dmicrobench.program=b/x.dart'));
        expect(
            (planRun('x.dart', target)[1] as RunCommand)
                .arguments
                .where((a) => a.contains('microbench.program')),
            isEmpty);
      }
    });

    test('js and wasm: node may write the files --save and -o name', () {
      for (final target in ['js', 'wasm']) {
        final node = planRun('x.dart', target, arguments: [
          '-q',
          '-s',
          'run.jsonl',
          '-o',
          'a.md',
          '--out=b.html',
        ]).last as RunCommand;
        expect(node.files, {'run.jsonl', 'a.md', 'b.html'});
      }
    });

    test('js and wasm: a share compiles a process the runner pools', () {
      bool pooling(String a) =>
          a.contains('microbench.share') || a.contains('microbench.progress');
      for (final target in ['js', 'wasm']) {
        final compile = planRun('x.dart', target, share: 3)[1] as RunCommand;
        expect(compile.arguments.where(pooling),
            ['-Dmicrobench.share=3', '-Dmicrobench.progress=true']);
        expect((planRun('x.dart', target)[1] as RunCommand).arguments,
            isNot(contains(predicate<String>(pooling))));
      }
    });

    test('js and wasm: the runner tells the program of its terminal', () {
      bool told(String a) =>
          a.contains('microbench.columns') || a.contains('microbench.color');
      for (final target in ['js', 'wasm']) {
        List<String> defines({int? columns, bool color = true}) =>
            (planRun('x.dart', target, columns: columns, color: color)[1]
                    as RunCommand)
                .arguments
                .where(told)
                .toList();
        expect(defines(columns: 100), ['-Dmicrobench.columns=100']);
        expect(defines(columns: 80, color: false),
            ['-Dmicrobench.columns=80', '-Dmicrobench.color=false']);
        // NO_COLOR goes without a terminal too, for --format=rich.
        expect(defines(color: false), ['-Dmicrobench.color=false']);
        // Without a terminal, nothing.
        expect(defines(), isEmpty);
      }
    });

    test('rejects an unknown target', () {
      expect(
          () => planRun('x.dart', 'native'),
          throwsWith<ArgumentError>('Invalid argument (target): '
              'not one of [jit, aot, js, wasm]: "native"'));
    });
  });

  group('runStep', () {
    test('a command with files: writes those it frames, forwards the rest',
        () async {
      final script = writeIn(temp(), 'echo.dart',
          'void main(List<String> a) => a.forEach(print);');
      final allowed = pathIn(temp(), 'out/sub/run.jsonl');
      final other = pathIn(temp(), 'other.txt');
      final lines = <String>[];
      final written = <String, String>{};
      final failed = await runStep(
        RunCommand(Platform.resolvedExecutable, [
          script,
          'before',
          ...frame(allowed, 'a\nb\n'),
          ...frame(other, 'c'),
          'after',
        ], files: {
          allowed
        }),
        output: lines.add,
        onFile: (path, text) => written[path] = text,
      );
      expect(failed, isNull);
      expect(File(allowed).readAsStringSync(), 'a\nb\n');
      expect(File(other).existsSync(), isFalse);
      expect(lines, ['before', ...frame(other, 'c'), 'after']);
      expect(written, {allowed: 'a\nb\n'});
    });

    test('a command with files: its exit code', () async {
      final script = writeIn(temp(), 'fail.dart',
          'import "dart:io";\nvoid main() { exitCode = 3; }\n');
      expect(
          await runStep(
              RunCommand(Platform.resolvedExecutable, [script], files: {}),
              output: (_) {}),
          startsWith('Failed with exit code 3: '));
    });
  });

  group('poolProcesses', () {
    /// A stand-in for a program on node: prints the lines of [path].
    RunCommand printing(String path, Set<String> files) => RunCommand(
        Platform.resolvedExecutable,
        [
          writeIn(
              temp(),
              'print.dart',
              'import "dart:io";\nvoid main(List<String> a) => '
                  'File(a.single).readAsLinesSync().forEach(print);\n'),
          path,
        ],
        files: files);

    test('runs each process, keeping the tables it saves and its progress',
        () async {
      final save = pathIn(temp(), 'process.jsonl');
      final output = writeIn(
          temp(),
          'output.txt',
          [
            'the tables, as the program prints them',
            '$childLinePrefix{"b":[],"r":0,"R":0,"q":0,"v":false,"n":1,'
                '"d":"T / g / r"}',
            ...frame(save,
                '${jsonEncode(_table(Measurement.fromSamples([1, 2])))}\n'),
          ].join('\n'));
      final shown = StringBuffer();
      final (:runs, :failure) = await poolProcesses(printing(output, {save}), 2,
          progress: ProgressReporter(
              mode: ProgressMode.plain,
              out: shown,
              state: ProgressState('t', 2),
              statistic: Statistic.trimmedMean,
              clock: () => 0));
      expect(failure, isNull);
      expect([
        for (final run in runs)
          run.single.suites.single.rows.single.cells.single!.sampleMicros,
      ], [
        [1, 2],
        [1, 2],
      ]);
      // Kept, not written.
      expect(File(save).existsSync(), isFalse);
      expect('$shown', contains('[1/2] 1 T / g / r'));
      expect('$shown', contains('[2/2] process done: 1 cells'));
    });

    test('a process that fails stops the run, with its standard error',
        () async {
      final script = writeIn(
          temp(),
          'fail.dart',
          'import "dart:io";\nvoid main() { stderr.writeln("broken"); '
              'exitCode = 3; }\n');
      final node = RunCommand(Platform.resolvedExecutable, [script]);
      final (:runs, :failure) = await poolProcesses(node, 3);
      expect(runs, isEmpty);
      expect(failure, 'Failed with exit code 3: $node\nbroken');
    });

    test('a process that does not start', () async {
      final node = RunCommand(pathIn(temp(), 'missing'), const []);
      final (:runs, :failure) =
          await poolProcesses(node, 2, label: 'x.dart (js)');
      expect(runs, isEmpty);
      expect(failure, startsWith('Failed to start $node for x.dart (js): '));
    });
  });

  group('reportPooled', () {
    final cell = Measurement.fromSamples([1, 1.5, 2]);

    test('shows the tables, saves them and writes each --out', () {
      final save = pathIn(temp(), 'run.jsonl');
      final md = pathIn(temp(), 'r.md');
      final html = pathIn(temp(), 'r.html');
      final lines = <String>[];
      expect(
          reportPooled([_table(cell)],
              _options(['--save=$save', '--out=$md', '-o', html]), lines.add),
          isNull);
      // On the terminal in the format of the first --out.
      expect(lines.single, contains('| g | r |'));
      expect(lines.single, isNot(endsWith('\n')));
      expect(
          Comparison.parseAll(File(save).readAsStringSync())
              .single
              .suites
              .single
              .rows
              .single
              .cells
              .single!
              .sampleMicros,
          [1, 1.5, 2]);
      expect(File(md).readAsStringSync(), contains('| g | r |'));
      expect(File(html).readAsStringSync(), contains('<table'));
    });

    test('in --format, else text', () {
      final lines = <String>[];
      reportPooled([_table(cell)], _options([]), lines.add);
      expect(lines.single, isNot(contains('| g | r |')));
      final md = pathIn(temp(), 'r.md');
      reportPooled(
          [_table(cell)], _options(['--format=md', '-o', md]), lines.add);
      expect(lines.last, contains('| g | r |'));
      expect(File(md).readAsStringSync(), contains('| g | r |'));
    });

    test('on a terminal that shows colors, rich unless a format is picked', () {
      final lines = <String>[];
      const terminal = RichRenderer(color: false);
      reportPooled([_table(cell)], _options([]), lines.add, terminal: terminal);
      expect(lines.single, contains('╭'));
      final md = pathIn(temp(), 'r.md');
      for (final picked in [
        ['--format=text'],
        ['-o', md],
      ]) {
        reportPooled([_table(cell)], _options(picked), lines.add,
            terminal: terminal);
        expect(lines.last, isNot(contains('╭')), reason: '$picked');
      }
    });

    test('--fail-on-warning: a message when a table has a warning', () {
      // A run faster than 1 ns: its work was probably optimized away.
      final warned = _table(fixed(0.0001));
      expect(warned.warnings, isNotEmpty);
      expect(reportPooled([warned], _options(['--fail-on-warning']), (_) {}),
          'A table has a warning, and --fail-on-warning was given');
      expect(reportPooled([warned], _options([]), (_) {}), isNull);
      final steady = _table(fixed(1));
      expect(steady.warnings, isEmpty);
      expect(reportPooled([steady], _options(['--fail-on-warning']), (_) {}),
          isNull);
    });

    test('nothing on the terminal without tables', () {
      final lines = <String>[];
      reportPooled(const [], _options([]), lines.add);
      expect(lines, isEmpty);
    });
  });

  group('gitCommit', () {
    /// Runs git with [args] in [dir], as a fixed author.
    Future<String> git(String dir, List<String> args) async {
      final result = await Process.run(
          'git',
          [
            '-c',
            'user.name=t',
            '-c',
            'user.email=t@t',
            '-c',
            'commit.gpgsign=false',
            ...args
          ],
          workingDirectory: dir);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.trim();
    }

    test('the hash, and +dirty once a tracked file changes', () async {
      final repo = temp().path;
      writeIn(temp(), 'a.txt', 'one');
      await git(repo, ['init', '-q']);
      await git(repo, ['add', 'a.txt']);
      await git(repo, ['commit', '-q', '-m', 'one']);
      final hash = await git(repo, ['rev-parse', 'HEAD']);
      expect(await gitCommit(repo), hash);
      // A file git does not track changes nothing.
      writeIn(temp(), 'new.txt', 'untracked');
      expect(await gitCommit(repo), hash);
      writeIn(temp(), 'a.txt', 'two');
      expect(await gitCommit(repo), '$hash+dirty');
    });

    test('null outside a repository, or without git', () async {
      expect(await gitCommit(temp().path), isNull);
      expect(await gitCommit('.', git: 'microbench-no-such-git'), isNull);
    });
  });

  group('programName', () {
    String native(String path) => path.split('/').join(Platform.pathSeparator);

    test('the path from the project, with / between folders', () {
      expect(programName(native('benchmark/x_benchmark.dart')),
          'benchmark/x_benchmark.dart');
      expect(programName(native('./benchmark/../benchmark/my bench.dart')),
          'benchmark/my bench.dart');
      expect(programName(File(native('benchmark/x.dart')).absolute.path),
          'benchmark/x.dart');
      final script = writeIn(temp(), 'b/x.dart', '');
      expect(programName(script, project: temp().path), 'b/x.dart');
    });

    test('the absolute path of a program outside the project', () {
      final script = writeIn(temp(), 'x.dart', '');
      expect(programName(script),
          File(script).absolute.path.replaceAll(r'\', '/'));
    });
  });

  group('findBenchmarks', () {
    test('*_benchmark.dart in folders, recursively, and named files', () {
      final a = writeIn(temp(), 'b/a_benchmark.dart', '');
      final c = writeIn(temp(), 'b/sub/c_benchmark.dart', '');
      writeIn(temp(), 'b/helper.dart', '');
      final file = writeIn(temp(), 'other.dart', '');
      expect(findBenchmarks([pathIn(temp(), 'b'), file]), [a, c, file]);
    });

    test('rejects a missing path', () {
      final missing = pathIn(temp(), 'missing');
      expect(
          () => findBenchmarks([missing]),
          throwsWith<FileSystemException>(
              "FileSystemException: No such file or directory, path = '$missing'"));
    });
  });

  group('projectMicrobenchVersion', () {
    /// A project in the temporary folder whose package config names
    /// [packages], and a microbench package folder `mb/` with [pubspec].
    String project(String packages, {String? pubspec}) {
      writeIn(temp(), 'p/.dart_tool/package_config.json', packages);
      if (pubspec != null) writeIn(temp(), 'mb/pubspec.yaml', pubspec);
      return pathIn(temp(), 'p');
    }

    String config(String rootUri) => '{"configVersion": 2, "packages": ['
        '{"name": "other", "rootUri": "../o/"}, '
        '{"name": "microbench", "rootUri": "$rootUri"}]}';

    test('the version line of the pubspec the package config names', () {
      // Relative to .dart_tool/, with or without the trailing slash.
      for (final root in ['../../mb', '../../mb/']) {
        expect(
            projectMicrobenchVersion(
                project(config(root), pubspec: 'name: m\nversion: 1.2.3\n')),
            '1.2.3');
      }
      expect(
          projectMicrobenchVersion(
              project(config('../../mb'), pubspec: 'version: "0.4.0" # q\n')),
          '0.4.0');
      // An absolute file URI, as for a package in the pub cache.
      final absolute = Directory(pathIn(temp(), 'mb')).absolute.uri;
      expect(
          projectMicrobenchVersion(
              project(config('$absolute'), pubspec: "version: '2.0.1'\n")),
          '2.0.1');
    });

    test('this project: the version this runner has', () {
      expect(projectMicrobenchVersion('.'), packageVersion);
    });

    test('null without a config, microbench, its pubspec or a version', () {
      expect(projectMicrobenchVersion(temp().path), isNull);
      expect(projectMicrobenchVersion(project('{not json')), isNull);
      expect(projectMicrobenchVersion(project('[]')), isNull);
      expect(
          projectMicrobenchVersion(
              project('{"packages": [{"name": "other", "rootUri": "../o/"}]}')),
          isNull);
      expect(projectMicrobenchVersion(project(config('../../none'))), isNull);
      expect(
          projectMicrobenchVersion(
              project(config('../../mb'), pubspec: 'name: m\n')),
          isNull);
    });
  });

  group('runBenchmarks', () {
    test('refuses a project on another microbench version', () async {
      writeIn(temp(), 'p/.dart_tool/package_config.json',
          '{"packages": [{"name": "microbench", "rootUri": "../../mb/"}]}');
      writeIn(temp(), 'mb/pubspec.yaml', 'version: 0.1.0\n');
      writeIn(temp(), 'b/ok_benchmark.dart', okScript);
      final lines = <String>[];
      final code = await runBenchmarks([pathIn(temp(), 'b')],
          targets: ['jit'], log: lines.add, project: pathIn(temp(), 'p'));
      expect(code, 1);
      expect(lines, [
        'This runner is microbench $packageVersion, but the project uses '
            "0.1.0. Run the project's own runner: dart run microbench"
      ]);
      // A patch release apart: the same options and files.
      final [major, minor, ...] = packageVersion.split('.');
      writeIn(temp(), 'mb/pubspec.yaml', 'version: $major.$minor.99\n');
      expect(
          await runBenchmarks([pathIn(temp(), 'b')],
              targets: ['jit'],
              arguments: ['--', 'x'],
              outputDir: pathIn(temp(), 'out'),
              log: (_) {},
              project: pathIn(temp(), 'p')),
          0);
    });

    test('passes the commit of the project', () async {
      final project = pathIn(temp(), 'p');
      writeIn(temp(), 'p/pubspec.yaml', 'name: p\n');
      for (final args in [
        ['init', '-q'],
        ['add', 'pubspec.yaml'],
        [
          '-c',
          'user.name=t',
          '-c',
          'user.email=t@t',
          '-c',
          'commit.gpgsign=false',
          'commit',
          '-q',
          '-m',
          'one'
        ],
      ]) {
        final r = await Process.run('git', args, workingDirectory: project);
        expect(r.exitCode, 0, reason: '${r.stderr}');
      }
      final hash = (await gitCommit(project))!;
      final script = writeIn(temp(), 'b/commit_benchmark.dart', '''
import 'dart:io';
void main() {
  exitCode = Platform.environment['MICROBENCH_COMMIT'] == '$hash' ? 0 : 9;
}
''');
      expect(
          await runBenchmarks([script],
              targets: ['jit'],
              outputDir: pathIn(temp(), 'out'),
              log: (_) {},
              project: project),
          0);
    });

    test('names each program in MICROBENCH_PROGRAM', () async {
      final script = writeIn(temp(), 'b/name_benchmark.dart', '''
import 'dart:io';
void main() {
  exitCode = Platform.environment['MICROBENCH_PROGRAM'] ==
      'b/name_benchmark.dart' ? 0 : 9;
}
''');
      expect(
          await runBenchmarks([script],
              targets: ['jit'],
              outputDir: pathIn(temp(), 'out'),
              log: (_) {},
              project: temp().path),
          0);
    });

    test('refuses a file to write with several targets', () async {
      final script = writeIn(temp(), 'ok_benchmark.dart', okScript);
      for (final option in [
        '--save=a.jsonl',
        '--update=a.jsonl',
        '--out=a.md'
      ]) {
        var ran = false;
        await expectLater(
            runBenchmarks([script],
                targets: ['jit', 'aot'],
                arguments: [option],
                log: (_) => ran = true),
            throwsWith<FormatException>('FormatException: a file of --save, '
                "--update or --out holds one target's tables: run each "
                'target with its own file'));
        expect(ran, isFalse);
      }
    });

    test('several programs read the --update file and save to their own',
        () async {
      final out = pathIn(temp(), 'out');
      // Each program writes down its arguments, and saves nothing.
      final scripts = [
        for (final name in ['a', 'b'])
          writeIn(temp(), '${name}_benchmark.dart', r'''
import 'dart:io';
void main(List<String> args) =>
    File('${Platform.script.toFilePath()}.args').writeAsStringSync(args.join('\n'));
'''),
      ];
      final lines = <String>[];
      expect(
          await runBenchmarks(scripts,
              targets: ['jit'],
              arguments: ['--update=all.jsonl'],
              outputDir: out,
              log: lines.add),
          0,
          reason: lines.join('\n'));
      for (final (i, name) in [(1, 'a'), (2, 'b')]) {
        expect(File('${scripts[i - 1]}.args').readAsLinesSync(),
            ['--update=all.jsonl', '--save=$out/$i-${name}_benchmark.jsonl']);
      }
      // Neither saved its tables, so the runner writes nothing.
      expect(lines.where((l) => l.startsWith('Wrote')), isEmpty);
    });

    test('refuses --out of several programs in a format of their own',
        () async {
      final a = writeIn(temp(), 'a_benchmark.dart', okScript);
      final b = writeIn(temp(), 'b_benchmark.dart', okScript);
      await expectLater(
          runBenchmarks([a, b],
              targets: ['jit'],
              arguments: ['--out=r.tsv', '--format=tsv'],
              log: (_) {}),
          throwsWith<FormatException>('FormatException: with several '
              'programs, --out takes a built-in --format\ntsv'));
    });

    test('refuses before anything runs what a run it pools would', () async {
      final script = writeIn(temp(), 'ok_benchmark.dart', okScript);
      for (final (arguments, message) in [
        (
          ['--processes=2', '--format=tsv'],
          'with several processes on js or wasm, --format takes a built-in '
              'format\ntsv'
        ),
        (['--full', '--statistic=mode'], 'unknown --statistic\nmode'),
      ]) {
        var ran = false;
        await expectLater(
            runBenchmarks([script],
                targets: ['jit', 'wasm'],
                arguments: arguments,
                log: (_) => ran = true),
            throwsWith<FormatException>('FormatException: $message'));
        expect(ran, isFalse);
      }
    });

    group('on the web, several processes', () {
      // Under build/, so the program resolves package:microbench.
      final build = buildDirPerTest('pooled_');

      test('are started and pooled by the runner', () async {
        final script = writeIn(build(), 'pooled_benchmark.dart', '''
import 'package:microbench/microbench.dart';

void main(List<String> args) => microbench(args, () {
      print('text between tables');
      suite('pooled', () => benchmark('r', () => 'pooled'.length));
    });
''');
        final saved = pathIn(build(), 'run.jsonl');
        final report = pathIn(build(), 'run.md');
        final lines = <String>[];
        final code = await runBenchmarks([
          script
        ], targets: [
          'js'
        ], arguments: [
          '--quick',
          '--samples=4',
          '--warmup=1',
          '--processes=2',
          // Shown as lines, since standard error is not a terminal.
          '--progress=plain',
          '--save=$saved',
          '--out=$report',
        ], outputDir: pathIn(build(), 'out'), log: lines.add);
        final output = lines.join('\n');
        expect(code, 0, reason: output);
        final cell = savedCell(saved);
        expect(cell.processRounds, hasLength(2));
        expect(cell.sampleMicros, hasLength(4));
        expect(File(report).readAsStringSync(), contains('| pooled | r |'));
        // The pooled tables, in the format of the first --out, and none of
        // what the processes print.
        expect(output, contains('| pooled | r |'));
        expect(output, isNot(contains('text between tables')));
        expect(output, isNot(contains('#microbench:')));
        expect(output, isNot(contains(childLinePrefix)));

        // The pooled tables, compared by the runner.
        lines.clear();
        final compared = await runBenchmarks([
          script
        ], targets: [
          'js'
        ], arguments: [
          '--quick',
          '--samples=4',
          '--warmup=1',
          '--processes=2',
          '--progress=off',
          '--baseline=$saved',
          '--threshold=1000000',
        ], outputDir: pathIn(build(), 'out'), log: lines.add);
        expect(compared, 0, reason: lines.join('\n'));
        expect(lines.join('\n'), contains('Compared with $saved:'));
        expect(lines.join('\n'), contains('1 unchanged'));
      },
          skip: _hasNode ? false : 'node is not installed',
          timeout: const Timeout(Duration(minutes: 4)));

      test('are not started when the program does not compile', () async {
        final script =
            writeIn(build(), 'broken_benchmark.dart', 'void main( {\n');
        final lines = <String>[];
        final code = await runBenchmarks([script],
            targets: ['js'],
            arguments: ['--processes=2', '--progress=off'],
            outputDir: pathIn(build(), 'out'),
            log: lines.add);
        expect(code, 1);
        expect(lines.last, startsWith('Failed with exit code '));
        expect(lines.last, contains('compile js'));
      }, timeout: const Timeout(Duration(minutes: 2)));

      test('stop at a process that fails', () async {
        final script = writeIn(build(), 'throws_benchmark.dart', '''
import 'package:microbench/microbench.dart';

void main(List<String> args) => microbench(args, () {
      throw StateError('broken');
    });
''');
        final lines = <String>[];
        final code = await runBenchmarks([script],
            targets: ['js'],
            arguments: ['--quick', '--processes=2', '--progress=off'],
            outputDir: pathIn(build(), 'out'),
            log: lines.add);
        expect(code, 1);
        expect(lines.last, startsWith('Failed with exit code '));
        expect(lines.last, contains('broken'));
      },
          skip: _hasNode ? false : 'node is not installed',
          timeout: const Timeout(Duration(minutes: 3)));
    });

    test('on the web, reads --baseline before anything runs', () async {
      final script = writeIn(temp(), 'ok_benchmark.dart', okScript);
      final notSaved = writeIn(temp(), 'not_saved.jsonl', 'not json\n');
      for (final (arguments, matcher) in [
        (
          ['--baseline=${pathIn(temp(), 'missing.jsonl')}'],
          isA<FileSystemException>(),
        ),
        (['--baseline=$notSaved'], isA<FormatException>()),
        // The program does not get --threshold: the runner compares.
        (
          ['--baseline=$notSaved', '--threshold=x'],
          isA<FormatException>()
              .having((e) => e.message, 'message', 'invalid --threshold'),
        ),
      ]) {
        var ran = false;
        await expectLater(
            runBenchmarks([script],
                targets: ['jit', 'js'],
                arguments: arguments,
                log: (_) => ran = true),
            throwsA(matcher));
        expect(ran, isFalse);
      }
    });

    group('on the web, --baseline', () {
      // Under build/, so the program resolves package:microbench.
      final build = buildDirPerTest('baseline_');

      /// The program fixed_benchmark.dart, whose one cell `T / g / r / x`
      /// takes [micros] each time.
      String program(double micros) =>
          writeIn(build(), 'fixed_benchmark.dart', '''
import 'package:microbench/microbench.dart';

class Fixed extends Benchmark {
  Fixed() : super('r', 1000);

  @override
  Future<Measurement> measure([
    MeasureOptions options = MeasureOptions.standard,
  ]) async =>
      Measurement(
        runtimeMicros: $micros,
        bestMicros: $micros,
        worstMicros: $micros,
        deviationMicros: 0,
        runs: 1000,
        samples: 1,
        size: 1000,
      );
}

void main(List<String> args) => microbench(args, () async {
      await compareTable(
          title: 'T', columns: ['x'], suites: {'g': (_) => [Fixed()]});
    });
''');

      test('is compared by the runner, before --save writes the same file',
          () async {
        final base = pathIn(build(), 'base.jsonl');
        final lines = <String>[];
        Future<int> run(String script, List<String> arguments) {
          lines.clear();
          return runBenchmarks([script],
              targets: ['js'],
              arguments: ['--progress=off', ...arguments],
              outputDir: pathIn(build(), 'out'),
              log: lines.add);
        }

        final script = program(10);
        expect(await run(script, ['--save=$base']), 0,
            reason: lines.join('\n'));
        // Without --save, the program saves its tables for the runner.
        expect(await run(script, ['--baseline=$base']), 0,
            reason: lines.join('\n'));
        expect(lines.join('\n'), contains('Compared with $base:'));
        expect(lines.join('\n'), contains('1 unchanged'));
        // After a report other tools read, on standard error instead.
        final json = await outputOf(() async {
          expect(await run(script, ['--baseline=$base', '--format=json']), 0,
              reason: lines.join('\n'));
        });
        expect(lines.join('\n'), isNot(contains('Compared with')));
        expect(
            Comparison.parseAll(
                lines.where((line) => line.startsWith('{')).join('\n')),
            hasLength(1));
        expect(json.error, contains('Compared with $base:'));
        expect(json.error, contains('1 unchanged'));

        program(20);
        expect(
            await run(
                script, ['--baseline=$base', '--threshold=10', '--save=$base']),
            1,
            reason: lines.join('\n'));
        expect(lines.join('\n'), contains('T / g / r / x'));
        expect(lines.join('\n'), contains('1 regression'));
        expect(lines.last, 'A cell regressed against --baseline=$base');
        expect(savedCell(base).runtimeMicros, 20);
      },
          skip: _hasNode ? false : 'node is not installed',
          timeout: const Timeout(Duration(minutes: 4)));
    });

    group('on the web, a terminal', () {
      // Under build/, so the program resolves package:microbench.
      final build = buildDirPerTest('terminal_');

      test('is told to the program, which shows rich tables', () async {
        final script = writeIn(build(), 'rich_benchmark.dart', '''
import 'package:microbench/microbench.dart';

void main(List<String> args) => microbench(args, () {
      suite('s', () => benchmark('r', () => 1));
    });
''');
        final lines = <String>[];
        // The runner's standard output on a terminal without colors.
        final code = await runZoned(
            () => runBenchmarks([
                  script
                ], targets: [
                  'js'
                ], arguments: [
                  '--quick',
                  '--samples=2',
                  '--warmup=1',
                  '--progress=off',
                ], outputDir: pathIn(build(), 'out'), log: lines.add),
            zoneValues: {
              outputTerminalZoneKey: (
                terminal: true,
                ansi: true,
                columns: 120,
                term: 'xterm',
                ci: false,
                color: false,
              ),
            });
        final output = lines.join('\n');
        expect(code, 0, reason: output);
        expect(output, contains('╭'));
        expect(output, contains('│ s │'));
        expect(output, isNot(contains('\x1b[')));
      },
          skip: _hasNode ? false : 'node is not installed',
          timeout: const Timeout(Duration(minutes: 3)));
    });

    test('runs each program in order and reports failures', () async {
      writeIn(temp(), 'b/ok_benchmark.dart', okScript);
      writeIn(temp(), 'b/env_benchmark.dart', '''
import 'dart:io';
void main() {
  exitCode = Platform.environment['MICROBENCH_ARGS'] == '["--","x"]' ? 0 : 7;
}
''');
      writeIn(temp(), 'b/fail_benchmark.dart',
          'import "dart:io";\nvoid main() { exitCode = 3; }\n');
      final lines = <String>[];
      final code = await runBenchmarks(
        [pathIn(temp(), 'b')],
        targets: ['jit'],
        arguments: ['--', 'x'],
        outputDir: pathIn(temp(), 'out'),
        log: lines.add,
      );
      expect(code, 1);
      expect(lines, hasLength(4));
      expect(lines[0], contains('env_benchmark.dart (jit)'));
      expect(lines[1], contains('fail_benchmark.dart (jit)'));
      expect(lines[2], startsWith('Failed with exit code 3: '));
      expect(lines[3], contains('ok_benchmark.dart (jit)'));
    });

    test('reports a process that fails to start, for each program', () async {
      final first = writeIn(temp(), 'first.dart', 'void main() {}');
      final second = writeIn(temp(), 'second.dart', 'void main() {}');
      final lines = <String>[];
      // Past the OS command-line limit, without depending on installed tools.
      final code = await runBenchmarks([first, second],
          targets: ['jit'],
          arguments: ['x' * (4 << 20)],
          outputDir: pathIn(temp(), 'out'),
          log: lines.add);
      expect(code, 1);
      expect(lines.where((s) => s.startsWith('Failed to start')), hasLength(2));
    });

    test('a missing node still runs the next target', () async {
      final script = writeIn(
          temp(), 'portable.dart', "void main() => print('ran portable');");
      final result = await Process.run(Platform.resolvedExecutable, [
        'bin/microbench.dart',
        '--target=js,jit',
        '--out-dir=${pathIn(temp(), 'out')}',
        script,
      ], environment: {
        'PATH': temp().path
      });
      expect(result.exitCode, 1);
      expect(result.stdout, contains('Failed to start node'));
      expect(result.stdout, contains('ran portable'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    group('several programs', () {
      // Under build/, so the programs resolve package:microbench.
      final build = buildDirPerTest('programs_');
      const quick = ['--quick', '--samples=2', '--warmup=1', '--progress=off'];

      /// Programs alpha and beta, each one untitled suite of its name, as
      /// suite() declares them, of one row r.
      List<String> programs() => [
            for (final name in ['alpha', 'beta'])
              writeIn(build(), '${name}_benchmark.dart', '''
import 'package:microbench/microbench.dart';

void main(List<String> args) => microbench(args, () {
      suite('$name', () => benchmark('r', () => '$name'.length));
    });
'''),
          ];

      /// The cell of the program [name] in the run saved at [path].
      Comparison tableOf(String path, String name) =>
          Comparison.parseAll(File(path).readAsStringSync())
              .singleWhere((t) => t.suites.single.name == name);

      test('--save, --out, --update and --baseline keep every program',
          () async {
        final [alpha, beta] = programs();
        final saved = pathIn(build(), 'all.jsonl');
        final report = pathIn(build(), 'all.md');
        final out = pathIn(build(), 'out');
        final lines = <String>[];
        Future<int> run(List<String> arguments) {
          lines.clear();
          return runBenchmarks([alpha, beta],
              targets: ['jit'],
              arguments: [...quick, ...arguments],
              outputDir: out,
              log: lines.add);
        }

        // Each program would write the files afresh: the runner joins them.
        expect(await run(['--save=$saved', '--out=$report']), 0,
            reason: lines.join('\n'));
        final tables = Comparison.parseAll(File(saved).readAsStringSync());
        expect(
            [for (final t in tables) t.suites.single.name], ['alpha', 'beta']);
        expect([for (final t in tables) t.environment['program']],
            [programName(alpha), programName(beta)]);
        expect(lines, contains('Wrote $saved from 2 programs'));
        expect(lines, contains('Wrote $report from 2 programs'));
        final markdown = File(report).readAsStringSync();
        expect(markdown, contains('| alpha | r |'));
        expect(markdown, contains('| beta | r |'));
        expect('> Measured on'.allMatches(markdown), hasLength(1));

        // --update: both read the file, which stays as it was for
        // --baseline until the runner puts each one's tables in their place.
        DateTime measured(String name) => tableOf(saved, name)
            .suites
            .single
            .rows
            .single
            .cells
            .single!
            .measuredAt!;
        final alphaAt = measured('alpha');
        final betaAt = measured('beta');
        expect(
            await run([
              '--update=$saved',
              '--filter=beta',
              '--baseline=$saved',
              '--threshold=1000000',
            ]),
            0,
            reason: lines.join('\n'));
        expect(lines, contains('Wrote $saved from 2 programs'));
        expect([
          for (final t in Comparison.parseAll(File(saved).readAsStringSync()))
            t.environment['program']
        ], [
          programName(alpha),
          programName(beta)
        ]);
        expect(measured('alpha'), alphaAt);
        expect(measured('beta').isAfter(betaAt), isTrue);

        // --baseline: each program compares with its own table only. Run
        // as a command, whose output includes the programs'.
        final result = await Process.run(Platform.resolvedExecutable, [
          'bin/microbench.dart',
          '--target=jit',
          '--out-dir=$out',
          ...quick,
          '--baseline=$saved',
          '--threshold=1000000',
          alpha,
          beta,
        ]);
        final output = '${result.stdout}${result.stderr}';
        expect(result.exitCode, 0, reason: output);
        expect('Compared with $saved:'.allMatches(output), hasLength(2));
        expect(output, contains('alpha / r / '));
        expect(output, contains('beta / r / '));
        expect(output, isNot(contains('added')), reason: output);
        expect(output, isNot(contains('removed')), reason: output);
      }, timeout: const Timeout(Duration(minutes: 4)));
    });

    test('writes the wasm runner first', () async {
      final script = writeIn(temp(), 'ok_benchmark.dart', okScript);
      final lines = <String>[];
      // Arguments past the OS limit, which MICROBENCH_ARGS carries too: the
      // compiler fails to start, so nothing compiles or writes to the
      // terminal, but the runner file is written before it.
      final code = await runBenchmarks(
        [script],
        targets: ['wasm'],
        arguments: ['x' * (4 << 20)],
        outputDir: pathIn(temp(), 'out'),
        log: lines.add,
      );
      expect(code, 1);
      expect(lines.last, startsWith('Failed to start'));
      expect(File(pathIn(temp(), 'out/ok_benchmark.run.mjs')).existsSync(),
          isTrue);
    });
  });
}
