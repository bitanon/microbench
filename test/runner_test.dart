// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The runner behind the `microbench` executable: what it plans for each
// target, which files it finds, and how it runs them.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/src/cli/runner.dart';
import 'package:microbench/src/frames.dart';
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

import 'io_utils.dart';
import 'utils.dart';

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

    test('js and wasm: the commit as a define', () {
      for (final target in ['js', 'wasm']) {
        final compile =
            planRun('x.dart', target, commit: 'abc+dirty')[1] as RunCommand;
        expect(compile.arguments, contains('-Dmicrobench.commit=abc+dirty'));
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
      );
      expect(failed, isNull);
      expect(File(allowed).readAsStringSync(), 'a\nb\n');
      expect(File(other).existsSync(), isFalse);
      expect(lines, ['before', ...frame(other, 'c'), 'after']);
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
