import 'dart:io';

import 'package:microbench/io.dart';

import 'common.dart';

// What a user's benchmark script does on a native runtime: `runMain` reads
// the command line, `--out` and `--save` write files, `--baseline` compares
// with them and sets the exit code, and `compileAndRun` turns the script
// into an executable. Every child process runs a small program written to a
// temporary folder next to this one.

Future<void> runner() async {
  section('Runner and files');
  final temp = Directory('build/integration')..createSync(recursive: true);
  String path(String name) => '${temp.path}/$name';

  // A script that declares two benchmarks and reads its arguments with
  // runSuite: exactly the shape the README recommends.
  final script = File(path('suite_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/suite.dart';

Future<void> main(List<String> args) => runSuite(args, () {
  group('Strings', () {
    benchmark('repeat', () => 'x' * 100);
    benchmark('buffer', () => (StringBuffer()..writeAll(List.filled(100, 'x'))).toString());
  });
});
''');

  // dart run <script> --save=<file> --quick: the arguments reach runMain.
  final saved = path('saved.jsonl');
  final run = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--save=$saved'],
  );
  check('dart run <script> exits 0', run.exitCode, 0);
  final savedText =
      File(saved).existsSync() ? File(saved).readAsStringSync() : '';
  final tables = parseComparisons(savedText);
  check('--save wrote one table', tables.length, 1);
  check('--save table title',
      tables.isEmpty ? null : tables.first.groups.single.name, 'Strings');

  // The same script under the runner, which compiles it to an executable,
  // with the ordinary options and a custom argument after --.
  final custom = File(path('custom_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/suite.dart';

Future<void> main(List<String> args) => runSuite(args, () {
  group('Args', () {
    benchmark('received', () => args.join(','));
  });
});
''');
  final compiled = path('custom.jsonl');
  final logs = <String>[];
  final code = await runBenchmarks(
    [custom.path],
    targets: const ['aot'],
    arguments: ['--quick', '--save=$compiled'],
    outputDir: path('aot'),
    log: logs.add,
  );
  check('runBenchmarks aot exits 0', code, 0);
  check('runBenchmarks ran one program', await _savedTitle(compiled), 'Args');
  show('runBenchmarks log', logs);

  // --baseline compares the run with the saved one. A threshold of 1000%
  // accepts any change, so the exit code does not depend on noise.
  final baseline = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--threshold=1000', '--baseline=$saved'],
  );
  show('--baseline output', _lastLine(baseline.stdout));
  check('--baseline exit code', baseline.exitCode, 0);

  // An invalid option prints the usage and exits 64.
  final invalid = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--nope'],
  );
  check('invalid argument exits 64', invalid.exitCode, 64);
  check('invalid argument prints usage',
      '${invalid.stdout}'.contains('Invalid argument'), true);

  // A plain main() with no runSuite reads MICROBENCH_ARGS, which the runner
  // sets, so `dart run microbench <file> -- --filter=...` filters it.
  final plain = File(path('plain_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/suite.dart';

void main() {
  group('Plain', () {
    benchmark('kept', () => 1);
    benchmark('dropped', () => 2);
  });
}
''');
  final plainCode = await runBenchmarks(
    [plain.path],
    targets: const ['jit'],
    arguments: ['--quick', '--filter=kept'],
    outputDir: path('jit'),
    log: logs.add,
  );
  check('plain main under the runner', plainCode, 0);

  // No programs found: a hint, and a failure.
  Directory(path('empty')).createSync();
  check('runBenchmarks with nothing',
      await runBenchmarks([path('empty')], log: logs.add), 1);
  check('runBenchmarks with a missing path',
      _throws(() => findBenchmarks([path('missing')])), true);

  // compileAndRun: compile a script and run it with arguments.
  final hello = File(path('hello.dart'))..writeAsStringSync('''
void main(List<String> args) => print('hello \${args.join(" ")}');
''');
  final helloCode = await compileAndRun(hello.path,
      arguments: ['microbench'], outputDir: path('exe'));
  check('compileAndRun', helloCode, 0);
  show('environmentSummary', environmentSummary());

  // runMain exits 64 on an invalid option and writes the usage to stdout,
  // which a zone cannot capture: run it as a child process.
  final mainScript = File(path('main_options.dart'))..writeAsStringSync('''
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => runMain(args, () {
  throw StateError('an invalid option must not run the body');
});
''');
  final badOption = await Process.run(
    Platform.resolvedExecutable,
    ['run', mainScript.path, '--oops'],
  );
  check('bad option exits 64', badOption.exitCode, 64);
  check('bad option prints usage',
      '${badOption.stdout}'.contains('Invalid argument: --oops'), true);
  final help = await Process.run(
      Platform.resolvedExecutable, ['run', mainScript.path, '--help']);
  check('--help exits 0', help.exitCode, 0);
  check('--help prints usage', '${help.stdout}'.contains('--format=FORMAT'),
      true);

  // findBenchmarks discovers *_benchmark.dart files under a directory.
  final found = findBenchmarks([temp.path]);
  checkThat('findBenchmarks found the scripts',
      found.any((f) => f.endsWith('suite_benchmark.dart')), found);
}

Future<String?> _savedTitle(String path) async {
  if (!File(path).existsSync()) return null;
  final tables = parseComparisons(File(path).readAsStringSync());
  return tables.isEmpty ? null : tables.first.groups.single.name;
}

String _lastLine(Object? output) {
  final lines = '$output'.trim().split('\n');
  return lines.last;
}

bool _throws(void Function() body) {
  try {
    body();
  } catch (_) {
    return true;
  }
  return false;
}
