import 'dart:convert';
import 'dart:io';

import 'package:microbench/io.dart';

import 'common.dart';

// What a user's benchmark script does on a native runtime: `microbench` reads
// the command line, `--out` and `--save` write files, `--baseline` compares
// with them and sets the exit code, and `dart run microbench` compiles and
// runs scripts. Every child process runs a small program written to a
// temporary folder next to this one.

Future<void> runner() async {
  section('Runner and files');
  final temp = Directory('build/integration')..createSync(recursive: true);
  String path(String name) => '${temp.path}/$name';

  // ReportFile: a StringSink that writes straight to disk, here without
  // echoing to stdout.
  final reportFile = ReportFile(path('report.txt'), echo: false);
  check('ReportFile.echo', reportFile.echo, false);
  reportFile
    ..write('rows: ')
    ..writeAll([1, 2, 3], ',')
    ..writeCharCode(0x21)
    ..writeln();
  reportFile.close();
  check('ReportFile contents', File(path('report.txt')).readAsStringSync(),
      'rows: 1,2,3!\n');

  // A script that declares two benchmarks and reads its arguments with
  // microbench: the shape the guides recommend for `dart run <file>`.
  final script = File(path('suite_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => microbench(args, () {
  suite('Strings', () {
    benchmark('repeat', () => 'x' * 100);
    benchmark('buffer', () => (StringBuffer()..writeAll(List.filled(100, 'x'))).toString());
  });
});
''');

  // dart run <script> --save=<file> --quick: the arguments reach microbench.
  final saved = path('saved.jsonl');
  final run = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--save=$saved'],
  );
  check('dart run <script> exits 0', run.exitCode, 0);
  final savedText =
      File(saved).existsSync() ? File(saved).readAsStringSync() : '';
  final tables = Comparison.parseAll(savedText);
  check('--save wrote one table', tables.length, 1);
  check('--save table title',
      tables.isEmpty ? null : tables.first.suites.single.name, 'Strings');

  // --list prints the rows --filter would pick, measuring nothing.
  final listed = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--list', '--save=${path('listed.jsonl')}'],
  );
  check('--list exits 0', listed.exitCode, 0);
  check(
      '--list prints each row',
      '${listed.stdout}'.trim().split(RegExp(r'\r?\n')),
      ['Strings / repeat', 'Strings / buffer']);
  check('--list saves nothing', File(path('listed.jsonl')).existsSync(), false);

  // --out=<file>.md writes the tables, then notes on how the run differs
  // from a release build (dart run is the JIT), then the machine they ran on
  // and the most memory the program held.
  final markdown = path('report.md');
  final written = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--out=$markdown'],
  );
  check('--out exits 0', written.exitCode, 0);
  final reportText =
      File(markdown).existsSync() ? File(markdown).readAsStringSync() : '';
  checkThat('--out ends with the machine and its peak memory',
      _measuredHere.hasMatch(reportText.split('\n\n').last), reportText);
  checkThat('--out notes the JIT',
      reportText.contains('> **Note:** Ran on the JIT'), reportText);

  // The same script under the runner, which compiles it to an executable,
  // with the ordinary options and a custom argument after --.
  final custom = File(path('custom_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => microbench(args, () {
  suite('Args', () {
    benchmark('received', () => args.join(','));
  });
});
''');
  final compiled = path('custom.jsonl');
  final aot = await _microbench([
    '--quick',
    '--save=$compiled',
    '--out-dir=${path('aot')}',
    custom.path,
    '--',
    'one',
    'two',
  ]);
  check('microbench aot exits 0', aot.exitCode, 0);
  check('microbench ran one program', await _savedTitle(compiled), 'Args');
  check('custom arguments reach the program',
      File(compiled).readAsStringSync().contains('received'), true);
  show('microbench log', _lastLine(aot.stdout));

  // --baseline compares the run with the saved one. A threshold of 1000%
  // accepts any change, so the exit code does not depend on noise.
  final baseline = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--threshold=1000', '--baseline=$saved'],
  );
  show('--baseline output', _lastLine(baseline.stdout));
  check('--baseline exit code', baseline.exitCode, 0);
  // After a report other tools read, the comparison goes to standard error,
  // so the report still parses.
  final json = await Process.run(
    Platform.resolvedExecutable,
    [
      'run',
      script.path,
      '--quick',
      '--threshold=1000',
      '--baseline=$saved',
      '--format=json',
    ],
  );
  check('--baseline leaves a JSON report whole',
      Comparison.parseAll('${json.stdout}').length, tables.length);
  check('--baseline after JSON compares on standard error',
      '${json.stderr}'.contains('Compared with $saved:'), true);

  // --update measures again only the suites --filter matches and those the
  // file lacks, and keeps the other cells: here none, so every cell keeps
  // its saved measurement and time.
  final updated = path('updated.jsonl');
  final update = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--quick', '--update=$saved', '--save=$updated'],
  );
  check('--update exit code', update.exitCode, 0);
  final updatedTables = Comparison.parseAll(
      File(updated).existsSync() ? File(updated).readAsStringSync() : '');
  final kept = BenchmarkDiff(tables, updatedTables);
  check('--update kept every cell', [for (final c in kept.changes) c.isKept],
      [true, true]);

  // report writes a saved run again, here in Markdown for the file's
  // extension, ending with the machine it was measured on, saved with it.
  final reported = path('reported.md');
  final reportRun = await _microbench(['report', '-o', reported, saved]);
  check('report exits 0', reportRun.exitCode, 0);
  final reportedText =
      File(reported).existsSync() ? File(reported).readAsStringSync() : '';
  checkThat('report wrote the table',
      reportedText.startsWith('| Benchmark | Variant |'));
  checkThat('report ends with the saved machine',
      _measuredHere.hasMatch(reportedText.split('\n\n').last), reportedText);

  // --fail-on-warning: exit code 1 when a table has a warning, as for
  // batches that varied by 50% on a busy machine; a note never fails.
  String savedCell(String name, double deviation) {
    final file = File(path(name))
      ..writeAsStringSync(jsonEncode(Comparison(
        columns: ['x'],
        environment: const {'runtime': 'jit'},
        suites: [
          ComparisonSuite('g', [
            ComparisonRow('r', [
              Measurement(
                runtimeMicros: 10,
                bestMicros: 10 - deviation,
                worstMicros: 10 + deviation,
                deviationMicros: deviation,
                runs: 1000,
                samples: 1,
              )
            ])
          ])
        ],
      ).toJson()));
    return file.path;
  }

  check(
      'report --fail-on-warning: a warning exits 1',
      (await _microbench(
              ['report', '--fail-on-warning', savedCell('busy.jsonl', 5)]))
          .exitCode,
      1);
  check(
      'report --fail-on-warning: a note exits 0',
      (await _microbench(
              ['report', '--fail-on-warning', savedCell('noted.jsonl', 0)]))
          .exitCode,
      0);

  // diff in Markdown, for a pull request comment, and in JSON for tools.
  final diffMarkdown = await _microbench(
      ['diff', '--format=md', '--threshold=1000', saved, updated]);
  check('diff --format=md exits 0', diffMarkdown.exitCode, 0);
  checkThat(
      'diff --format=md',
      '${diffMarkdown.stdout}'.startsWith('| Benchmark | Before |'),
      diffMarkdown.stdout);
  final diffJson = path('diff.json');
  await _microbench(['diff', '-o', diffJson, saved, updated]);
  checkThat(
      'diff -o diff.json',
      File(diffJson).existsSync() &&
          File(diffJson).readAsStringSync().contains('"changes"'));

  // An invalid option prints the usage and exits 64.
  final invalid = await Process.run(
    Platform.resolvedExecutable,
    ['run', script.path, '--nope'],
  );
  check('invalid argument exits 64', invalid.exitCode, 64);
  check('invalid argument prints usage',
      '${invalid.stdout}'.contains('microbench: unknown option --nope'), true);

  // A plain main() with no microbench reads MICROBENCH_ARGS, which the runner
  // sets, so `dart run microbench --filter=... <file>` filters it.
  final plain = File(path('plain_benchmark.dart'))..writeAsStringSync('''
import 'package:microbench/microbench.dart';

void main() {
  suite('Plain', () {
    benchmark('kept', () => 1);
    benchmark('dropped', () => 2);
  });
}
''');
  final jit = await _microbench([
    '--quick',
    '--target=jit',
    '--filter=kept',
    plain.path,
  ]);
  check('plain main under the runner', jit.exitCode, 0);
  check(
      'the filter reached plain main',
      '${jit.stdout}'.contains('kept') && !'${jit.stdout}'.contains('dropped'),
      true);

  // The js target runs dart2js output on node, timers included.
  if (_hasNode()) {
    final js = await _microbench([
      '--quick',
      '--target=js',
      '--out-dir=${path('js')}',
      plain.path,
    ]);
    check('plain main on the js target', js.exitCode, 0);

    // A program on node cannot write files: it prints them framed, and the
    // runner writes those --save and -o name.
    final webSaved = path('web.jsonl');
    final webReport = path('web.md');
    final web = await _microbench([
      '--quick',
      '--target=js',
      '--out-dir=${path('js')}',
      '--save=$webSaved',
      '-o',
      webReport,
      script.path,
    ]);
    check('the js target saves', web.exitCode, 0);
    check('the js target wrote --save', await _savedTitle(webSaved), 'Strings');
    checkThat(
        'the js target wrote -o',
        File(webReport).existsSync() &&
            File(webReport).readAsStringSync().contains('| Strings |'));
    checkThat('the runner kept the frames out of its output',
        !'${web.stdout}'.contains('#microbench:'));
    // dart2js times with performance.now() when the runner sets `window`;
    // without one, node's Date.now() moves in steps of 1 ms.
    final step = await _savedTimer(webSaved);
    checkThat('the js target times in steps under 1 ms',
        step != null && step < 1000000);

    // A program on node cannot start itself again: with --processes, the
    // runner starts each process and pools their samples.
    final pooledSaved = path('pooled.jsonl');
    final pooled = await _microbench([
      '--quick',
      '--processes=2',
      '--target=js',
      '--out-dir=${path('js')}',
      '--save=$pooledSaved',
      script.path,
    ]);
    check('the js target pools --processes', pooled.exitCode, 0);
    check('the js target saved cells of 2 processes',
        await _savedProcesses(pooledSaved), 2);
    checkThat('the runner showed the pooled tables',
        '${pooled.stdout}'.contains('Strings'));

    // Nor can it read files: the runner compares the run with --baseline.
    final compared = await _microbench([
      '--quick',
      '--target=js',
      '--out-dir=${path('js')}',
      '--baseline=$webSaved',
      '--threshold=1000000',
      script.path,
    ]);
    check('the js target compares with --baseline', compared.exitCode, 0);
    checkThat('the runner compared the js run',
        '${compared.stdout}'.contains('Compared with $webSaved:'));
  } else {
    print('js target => SKIPPED: node is not installed');
  }

  // No programs found: a hint, and a failure.
  Directory(path('empty')).createSync(recursive: true);
  check('microbench with nothing',
      (await _microbench([path('empty')])).exitCode, 1);
  // Programs not named *_benchmark.dart: the hint names one to run.
  final named = File(path('plain_names/codec.dart'))
    ..createSync(recursive: true);
  final plainNames = await _microbench([named.parent.path]);
  check('microbench with plain names', plainNames.exitCode, 1);
  checkThat(
      'the hint names a program',
      RegExp(r'dart run microbench \S*codec\.dart')
          .hasMatch('${plainNames.stdout}'));
  check('microbench with a missing path',
      (await _microbench([path('missing')])).exitCode != 0, true);
  show('describeEnvironment', describeEnvironment());

  // microbench exits 64 on an invalid option and writes the usage to stdout,
  // which a zone cannot capture: run it as a child process.
  final mainScript = File(path('main_options.dart'))..writeAsStringSync('''
import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => microbench(args, () {
  throw StateError('an invalid option must not run the body');
});
''');
  final badOption = await Process.run(
    Platform.resolvedExecutable,
    ['run', mainScript.path, '--quik'],
  );
  check('bad option exits 64', badOption.exitCode, 64);
  check(
      'bad option names the closest one',
      '${badOption.stdout}'
          .contains('unknown option --quik; did you mean --quick?'),
      true);
  final help = await Process.run(
      Platform.resolvedExecutable, ['run', mainScript.path, '--help']);
  check('--help exits 0', help.exitCode, 0);
  check('--help prints usage', '${help.stdout}'.contains('--format=FORMAT'),
      true);

  // dart run microbench init writes a first benchmark in the current
  // folder, then refuses to write over it.
  final project = Directory(path('init'));
  if (project.existsSync()) project.deleteSync(recursive: true);
  project.createSync();
  // Dart 3.0 needs a pubspec in the working directory to resolve an executable.
  File('${project.path}/pubspec.yaml').writeAsStringSync('''
name: init_consumer
environment:
  sdk: ^3.0.0
dev_dependencies:
  microbench:
    path: ../../../..
''');
  Future<ProcessResult> init() =>
      Process.run(Platform.resolvedExecutable, ['run', 'microbench', 'init'],
          workingDirectory: project.path);
  final first = await init();
  if (first.exitCode != 0) {
    throw StateError('microbench init exited ${first.exitCode}:\n'
        '${first.stdout}${first.stderr}');
  }
  check(
      'init wrote the starter',
      File('${project.path}/benchmark/example_benchmark.dart')
          .readAsStringSync()
          .contains("suite('Join 100 words'"),
      true);
  checkThat('init prints the next commands',
      '${first.stdout}'.contains('dart run microbench --quick'), first.stdout);
  check('init writes over no file', (await init()).exitCode, 1);

  // ReportFile writes through to disk and creates its folders.
  final report = ReportFile(path('report/REPORT.md'))..writeln('| table |');
  report.close();
  check('ReportFile wrote the file',
      File(path('report/REPORT.md')).readAsStringSync(), '| table |\n');
}

/// Runs `dart run microbench [args]` from this package.
/// The last line of a report measured on this machine: its description,
/// then the peak memory of the program.
final _measuredHere = RegExp('^> Measured on '
    '${RegExp.escape(describeEnvironment())}; peak memory [0-9.]+ [KMGT]?i?B\n\$');

Future<ProcessResult> _microbench(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['run', 'microbench', ...args],
      runInShell: false,
    );

bool _hasNode() {
  try {
    return Process.runSync('node', const ['--version'], runInShell: true)
            .exitCode ==
        0;
  } catch (_) {
    return false;
  }
}

Future<String?> _savedTitle(String path) async {
  if (!File(path).existsSync()) return null;
  final tables = Comparison.parseAll(File(path).readAsStringSync());
  return tables.isEmpty ? null : tables.first.suites.single.name;
}

/// The processes the first cell saved in [path] was measured in.
Future<int?> _savedProcesses(String path) async {
  if (!File(path).existsSync()) return null;
  final tables = Comparison.parseAll(File(path).readAsStringSync());
  if (tables.isEmpty) return null;
  return tables.first.suites.first.rows.first.cells.first?.processRounds.length;
}

/// The timer step, in nanoseconds, saved with the first table in [path].
Future<int?> _savedTimer(String path) async {
  if (!File(path).existsSync()) return null;
  final tables = Comparison.parseAll(File(path).readAsStringSync());
  final timer = tables.isEmpty ? null : tables.first.environment['timer'];
  return timer == null ? null : int.tryParse(timer.split(' ').first);
}

String _lastLine(Object? output) {
  final lines = '$output'.trim().split('\n');
  return lines.last;
}
