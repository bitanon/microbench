// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'comparison.dart';
import 'diff.dart';
import 'environment.dart';
import 'observer.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'pool.dart';
import 'progress.dart';
import 'renderers.dart';
import 'settings.dart';
import 'statistic.dart';
import 'suite.dart';

/// The options every benchmark program accepts, for the usage texts.
const programOptionsUsage = '''
  --quick             short runs, for trying things out
  --full              long runs, for close calls and published numbers
  --statistic=NAME    how samples become the reported time: trimmed-mean
                      (default), p10, median, fenced-mean, iq-mean,
                      hodges-lehmann or mean
  --batch=MS          the time one timed batch should take, in milliseconds
  --processes=N       measure in N processes, one after another, and pool
                      their samples (default: 3 with --full, else 1)
  --filter=REGEX      only rows whose "title / group / row" matches,
                      ignoring case
  --format=FORMAT    text, markdown, html, json, or a name registered in
                      BenchmarkSettings.formats (default: from --out, else text)
  --out=FILE          also write the tables to FILE
  --save=FILE         save every result as JSON lines, for --baseline or diff
  --baseline=FILE     compare with saved results; exit code 1 on a regression
  --threshold=PCT     smallest change --baseline reports (default: 5)
  --update=FILE       measure again only the groups --filter matches and
                      those FILE lacks, keep FILE's other cells, and report
                      them all; FILE must come from the same runtime, Dart
                      version, operating system and processor count
  --merge=MODE        how --update merges a group measured again: replace
                      (default), or pool its samples with the saved ones
  --force             let --update use a FILE from another environment
  --verify            fail if the rows of a group return different results
  --progress=MODE     how progress shows on standard error: auto (default),
                      rich, line, plain or off''';

const _usage = '''
Options:
$programOptionsUsage
  -h, --help          show this help

With no arguments, options come from the MICROBENCH_ARGS environment
variable: a JSON list, or options separated by spaces.
''';

const _flags = ['--quick', '--full', '--verify', '--force'];
const _valued = [
  '--filter',
  '--format',
  '--out',
  '--save',
  '--baseline',
  '--threshold',
  '--update',
  '--merge',
  '--statistic',
  '--batch',
  '--processes',
  '--progress',
  '--process-share',
];

/// Whether [argument] is one of [programOptionsUsage], in its accepted form:
/// a flag alone, or a valued option with `=`.
bool isProgramOption(String argument) {
  final eq = argument.indexOf('=');
  return eq < 0
      ? _flags.contains(argument)
      : _valued.contains(argument.substring(0, eq));
}

/// The define that carries arguments into programs compiled for the web,
/// where `main` gets none: a JSON list, set by `--target=js,wasm`.
const _definedArgs = String.fromEnvironment('microbench.args');

/// [args]; when empty, the arguments in [defined] (a JSON list); when that
/// is empty too, those in [environment], by default the `MICROBENCH_ARGS`
/// environment variable (a JSON list, or options separated by spaces).
List<String> effectiveArgs(
  List<String> args, [
  String defined = _definedArgs,
  String? environment,
]) {
  if (args.isNotEmpty) return args;
  if (defined.isNotEmpty) return _jsonList(defined);
  final env = (environment ?? platform.environmentArgs() ?? '').trim();
  if (env.startsWith('[')) return _jsonList(env);
  return [
    for (final a in env.split(RegExp(r'\s+')))
      if (a.isNotEmpty) a
  ];
}

List<String> _jsonList(String json) => switch (jsonDecode(json)) {
      List<Object?> list => [for (final a in list) '$a'],
      _ => throw FormatException('Expected a JSON list', json),
    };

/// The program options in [args] by name, with `null` for a flag, and
/// whether help was asked for; `null` if an argument is not an option.
({Map<String, String?> values, bool help})? _parse(List<String> args) {
  final values = <String, String?>{};
  for (final arg in args) {
    if (arg == '--') break; // the program's own arguments follow
    if (arg == '-h' || arg == '--help') return (values: values, help: true);
    if (!isProgramOption(arg)) return null;
    final eq = arg.indexOf('=');
    values[eq < 0 ? arg : arg.substring(0, eq)] =
        eq < 0 ? null : arg.substring(eq + 1);
  }
  return (values: values, help: false);
}

const _renderers = <String, TableRenderer>{
  'text': TextTableRenderer(),
  'markdown': MarkdownTableRenderer(),
  'md': MarkdownTableRenderer(),
  'html': HtmlTableRenderer(),
  'json': JsonTableRenderer(),
};

/// The format name of [path]: its extension when [formats] names it, else a
/// built-in one for the common extensions, else `text`.
String _formatOfPath(String path, Map<String, TableRenderer> formats) {
  final dot = path.lastIndexOf('.');
  final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return switch (extension) {
    '' => 'text',
    _ when formats.containsKey(extension) => extension,
    'md' => 'markdown',
    'html' || 'htm' => 'html',
    'json' || 'jsonl' => 'json',
    _ => 'text',
  };
}

/// The renderer a report written by a command (not a program) uses: the
/// one `--format` [format] names, else the one the extension of [out]
/// names, else text. Only the built-in formats are known.
///
/// Throws:
/// - [FormatException] if [format] is unknown.
TableRenderer commandRenderer(String? format, String? out) {
  final name = format ?? (out == null ? 'text' : _formatOfPath(out, const {}));
  return _renderers[name] ?? (throw FormatException('unknown --format', name));
}

/// The settings that [values] ask for. The renderer is the one `--format`
/// names, or, with `--out` only, the one the file's extension names.
/// `--statistic` and `--batch` apply to the preset that `--quick` or
/// `--full` names, else to [base], else to the standard options.
///
/// Throws:
/// - [FormatException] if `--format`, `--filter`, `--threshold`,
///   `--statistic`, `--batch` or `--merge` is invalid.
BenchmarkSettings _settings(
  Map<String, String?> values,
  Map<String, TableRenderer> formats, {
  BenchmarkOptions? base,
}) {
  final out = values['--out'];
  final format =
      values['--format'] ?? (out == null ? null : _formatOfPath(out, formats));
  final renderer =
      format == null ? null : formats[format] ?? _renderers[format];
  if (format != null && renderer == null) {
    throw FormatException('unknown --format', format);
  }
  if (double.tryParse(values['--threshold'] ?? '5') == null) {
    throw FormatException('invalid --threshold', values['--threshold']);
  }
  if (values['--merge'] case final merge?
      when merge != 'replace' && merge != 'pool') {
    throw FormatException('unknown --merge', merge);
  }
  final preset = values.containsKey('--full')
      ? BenchmarkOptions.full
      : values.containsKey('--quick')
          ? BenchmarkOptions.quick
          : null;
  final label = values['--statistic'];
  final statistic = label == null ? null : Statistic.byLabel(label);
  if (label != null && statistic == null) {
    throw FormatException('unknown --statistic', label);
  }
  final batchText = values['--batch'];
  final batchMs = batchText == null ? null : double.tryParse(batchText);
  if (batchText != null && (batchMs == null || !(batchMs > 0))) {
    throw FormatException('invalid --batch', batchText);
  }
  final batch =
      batchMs == null ? null : Duration(microseconds: (batchMs * 1000).round());
  return BenchmarkSettings(
    options: statistic == null && batch == null
        ? preset
        : (preset ?? base ?? BenchmarkOptions.standard)
            .copyWith(statistic: statistic, batchTarget: batch),
    filter: switch (values['--filter']) {
      final f? => RegExp(f, caseSensitive: false),
      _ => null
    },
    renderer: renderer,
    formats: formats,
    verify: values.containsKey('--verify'),
  );
}

/// The number of processes [values] ask for: `--processes`, by default 3
/// with `--full` and 1 otherwise.
///
/// Throws:
/// - [FormatException] if `--processes` is not a positive whole number.
int _processes(Map<String, String?> values) {
  final text = values['--processes'];
  if (text == null) return values.containsKey('--full') ? 3 : 1;
  final n = int.tryParse(text);
  if (n == null || n < 1) throw FormatException('invalid --processes', text);
  return n;
}

/// How many processes [values] split each measurement between: the
/// `--process-share` a process of `--processes` gets from its parent;
/// otherwise 1.
///
/// Throws:
/// - [FormatException] if `--process-share` is not a positive whole number.
int _processShare(Map<String, String?> values) {
  final text = values['--process-share'];
  if (text == null) return 1;
  final n = int.tryParse(text);
  if (n == null || n < 1) {
    throw FormatException('invalid --process-share', text);
  }
  return n;
}

/// [options] for one of [processes] processes that measure together: the
/// samples, rounds and time cap are split between them, so pooling them
/// takes as many samples as one process would, in about the same time.
/// Every process gets at least 2 rounds when [options] has 2 or more.
BenchmarkOptions shareOptions(BenchmarkOptions options, int processes) {
  if (processes <= 1) return options;
  final rounds = (options.rounds / processes).ceil();
  return options.copyWith(
    samples: (options.samples / processes).ceil(),
    rounds: math.max(math.min(options.rounds, 2), rounds),
    duration: options.duration ~/ processes,
  );
}

/// The options files and comparing are left out of: the other processes of
/// `--processes` measure, and this one reports.
const _reportOnly = [
  '--out',
  '--save',
  '--baseline',
  '--threshold',
  '--merge',
  '--force',
  '--format',
  '--processes',
  '--progress',
  '--process-share',
];

/// [args] for another of [processes] processes: without [_reportOnly]
/// options before `--`, measuring in that process only its share.
List<String> _otherProcessArgs(List<String> args, int processes) {
  final end = args.indexOf('--');
  final options = end < 0 ? args : args.sublist(0, end);
  return [
    for (final a in options)
      if (!_reportOnly.any((o) => a == o || a.startsWith('$o='))) a,
    '--processes=1',
    '--format=json',
    '--process-share=$processes',
    if (end >= 0) ...args.sublist(end),
  ];
}

/// The zone key of a function that replaces starting this program again
/// for `--processes` (see `runAgain` in `platform_io.dart`), for tests. It
/// gets the arguments and, when progress is shown, a function for the
/// process's state lines.
const runAgainZoneKey = #microbench.runAgain;

/// The zone key of a function that replaces where progress goes and how it
/// is shown, for tests: it returns what `progressTerminal` in
/// `platform_io.dart` returns, and gets the sink and clock to use.
const progressZoneKey = #microbench.progress;

/// The zone key that, set to `true` with [progressZoneKey], has a rich or
/// line display drawn as in a real run, through [ProgressMessages], but by
/// a reporter in this isolate, for tests.
const progressElsewhereZoneKey = #microbench.progressElsewhere;

/// The function behind [progressZoneKey].
typedef ProgressPlatform = ({
  ({
    bool web,
    bool terminal,
    bool ansi,
    int columns,
    int lines,
    String? term,
    bool ci,
    bool color,
  }) terminal,
  StringSink sink,
  int Function() clock,
  bool child,
});

/// The cells in [tables]: rows times columns, per group.
int _cellCount(List<Comparison> tables) => [
      for (final t in tables)
        for (final g in t.groups) g.rows.length * t.columns.length,
    ].fold(0, (a, b) => a + b);

/// The cells that [body] and the benchmarks it declares would measure with
/// [filter] and [saved], counted without measuring them: [body] runs with
/// its tables and prints discarded, and every builder for column 0 is
/// called once. `null` when [body] throws or measures something itself
/// (see [CountingStopped]).
Future<int?> _countCells(
  FutureOr<void> Function() body,
  RegExp? filter,
  SavedRun? saved,
) async {
  var cells = 0;
  final settings = BenchmarkSettings(filter: filter, out: StringBuffer());
  try {
    await runZoned(
      () => countingDeclared(() => settings.apply(() async {
            await body();
            await runDeclared();
          })),
      zoneValues: {
        runMainZoneKey: true,
        cellCountZoneKey: (int n) => cells += n,
        if (saved != null) savedRunZoneKey: saved,
      },
      zoneSpecification: ZoneSpecification(print: (_, __, ___, ____) {}),
    );
  } on Object {
    return null;
  }
  return cells;
}

/// The display `--progress` asks for, or `null` for none. A rich or line
/// display on a real terminal is drawn by another isolate, whose clock
/// keeps moving while a synchronous benchmark holds this one.
///
/// Throws:
/// - [FormatException] if `--progress` is invalid.
Future<Progress?> _progress(
  Map<String, String?> values,
  BenchmarkOptions options,
  int processes,
) async {
  final flag = values['--progress'] ?? 'auto';
  final test = Zone.current[progressZoneKey] as ProgressPlatform?;
  final ProgressPlatform io = test ??
      // coverage:ignore-start
      // Only in a real run; tests set progressZoneKey.
      (
        terminal: platform.progressTerminal(),
        sink: platform.progressSink(),
        clock: platform.progressClock(),
        child: platform.isProgressChild(),
      );
  // coverage:ignore-end
  final t = io.terminal;
  final mode = io.child
      ? ProgressMode.child
      : selectProgressMode(flag,
          web: t.web,
          terminal: t.terminal,
          ansi: t.ansi,
          term: t.term,
          ci: t.ci);
  if (mode == ProgressMode.off) return null;
  final preset = values.containsKey('--full')
      ? 'full'
      : values.containsKey('--quick')
          ? 'quick'
          : 'standard';
  final label = [
    preset,
    if (processes > 1) '$processes processes',
    options.statistic.label.replaceAll('-', ' '),
  ].join(mode == ProgressMode.rich ? ' · ' : ', ');
  final drawn = mode == ProgressMode.rich || mode == ProgressMode.line;
  if (drawn && test == null) {
    // coverage:ignore-start
    // Only on a real terminal; platform_io's tests spawn the isolate.
    return platform.progressElsewhere(
      mode: mode,
      label: label,
      processes: processes,
      statistic: options.statistic,
      columns: t.columns,
      lines: t.lines,
      color: t.color,
    );
    // coverage:ignore-end
  }
  final reporter = ProgressReporter(
    mode: mode,
    out: io.sink,
    state: ProgressState(label, processes),
    statistic: options.statistic,
    clock: io.clock,
    columns: t.columns,
    lines: t.lines,
    color: t.color,
    // Only drawn as in another isolate does it write console text; tests
    // see it among the progress.
    console: io.sink,
  );
  if (drawn && Zone.current[progressElsewhereZoneKey] == true) {
    return ProgressMessages((m) => applyProgressMessage(reporter, m),
        (summary) => reporter.finish(summary: summary));
  }
  return reporter;
}

/// The cells of the other processes of `--processes`, measured one after
/// another before this one; `null` with one process, or on the web, where
/// a program cannot start itself (said on [console] when `--processes` was
/// given). [progress] shows how they are doing.
Future<PooledRuns?> _otherProcesses(
  List<String> args,
  Map<String, String?> values,
  int processes,
  StringSink console,
  Progress? progress,
) async {
  if (processes < 2) return null;
  if (!platform.canRunAgain()) {
    // coverage:ignore-start
    // Only on the web, which the node and wasm tests cover.
    if (values.containsKey('--processes')) {
      console.write('--processes needs a native runtime; measuring in one '
          'process.\n');
    }
    return null;
    // coverage:ignore-end
  }
  final runAgain = Zone.current[runAgainZoneKey] as Future<String> Function(
          List<String> args, void Function(String json)? onProgress)? ??
      // coverage:ignore-start
      // Only in a real run, which the --processes tests start as separate
      // processes, out of reach of in-process coverage.
      (args, onProgress) => platform.runAgain(args, onProgress: onProgress);
  // coverage:ignore-end
  final runs = <List<Comparison>>[];
  final other = _otherProcessArgs(args, processes);
  final stop =
      progress == null ? null : platform.everyQuarterSecond(progress.tick);
  try {
    for (var i = 1; i < processes; i++) {
      progress?.startProcess(i);
      final tables =
          parseComparisons(await runAgain(other, progress?.childLine));
      progress?.endProcess(_cellCount(tables));
      runs.add(tables);
    }
  } finally {
    stop?.call();
  }
  return PooledRuns(runs);
}

/// The settings of [args], by default the options the program was started
/// with (see [effectiveArgs]); the defaults when there are none, or when
/// they are malformed (the runner rejects malformed options itself, so the
/// program was started some other way).
BenchmarkSettings environmentSettings([List<String>? args]) {
  if (_parse(args ?? effectiveArgs(const []))
      case (values: final values, help: false)) {
    try {
      return _settings(values, const {});
    } on FormatException {
      // Malformed: fall through to the defaults.
    }
  }
  return const BenchmarkSettings();
}

/// Runs a benchmark program's [body] with the options in [args], the
/// command line given to `main`, and then the `benchmark`s it declared.
///
/// ```dart
/// void main(List<String> args) => runMain(args, () {
///   group('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// });
/// ```
///
/// Every `compare`, `matrix`, `runComparison` and `benchmark` inside [body]
/// picks up the options unless its own arguments say otherwise:
/// `--quick`, `--full`, `--statistic`, `--batch`, `--processes`,
/// `--filter`, `--format`, `--out`, `--save`, `--baseline`, `--threshold`,
/// `--update`, `--merge`, `--force` and `--verify`. Settings that [args] leave
/// out come from an enclosing [BenchmarkSettings.apply].
///
/// A plain `void main()` needs no `runMain` when started by
/// `dart run microbench`, which passes the options in the
/// `MICROBENCH_ARGS` environment variable. `runMain` is what makes
/// `dart run my_benchmark.dart --quick` work too, and what writes files.
///
/// With `--processes=N` (by default 3 with `--full`), the program first
/// runs itself N-1 more times, one after another, and every cell pools the
/// samples of all N processes (see `Measurement.pooled`); only this process
/// writes tables and files.
///
/// With `--update=FILE`, only the groups that `--filter` matches and those
/// FILE lacks are measured; every other group shows FILE's cells, so the
/// program writes its whole report, its own text included. A group
/// measured again replaces FILE's cells, or with `--merge=pool` pools with
/// them. FILE must come from the same runtime, Dart version, operating
/// system and processor count, unless `--force` is given; otherwise, as
/// when FILE cannot be read, nothing is measured and the exit code is 1.
///
/// When `--format` or `--out` picks the renderer, the report ends with its
/// `TableRenderer.trailer`: in Markdown and HTML, a line naming the number
/// of logical processors, the operating system and the Dart version (see
/// `environmentSummary`).
///
/// Files (`--out`, `--save`, `--baseline`, `--update`) and `--processes`
/// need `dart:io`; on the web, redirect the output instead. An invalid
/// option prints the usage and sets exit code 64; a regression against
/// `--baseline` sets exit code 1.
Future<void> runMain(List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final effective = effectiveArgs(args);
  final command = _parse(effective);
  if (command == null) {
    final bad = effective.firstWhere((a) => !isProgramOption(a));
    console.write('Invalid argument: $bad\n\n$_usage');
    platform.setExitCode(64);
    return;
  }
  if (command.help) {
    console.write(_usage);
    return;
  }
  final values = command.values;
  final outer = BenchmarkSettings.current;
  BenchmarkSettings parsed;
  int processes;
  int share;
  Progress? progress;
  try {
    parsed = _settings(values, outer.formats, base: outer.options);
    processes = _processes(values);
    share = _processShare(values);
    progress = await _progress(
        values,
        parsed.options ?? outer.options ?? BenchmarkOptions.standard,
        processes);
  } on FormatException catch (e) {
    console.write('Invalid option: ${e.message}: ${e.source}\n\n$_usage');
    platform.setExitCode(64);
    return;
  }
  final child = values.containsKey('--process-share');
  final List<Comparison>? savedTables;
  try {
    savedTables = _savedTables(values, child);
  } on _UpdateRefused catch (e) {
    await progress?.finish(summary: false);
    console.write('${e.message}\n');
    platform.setExitCode(1);
    return;
  }
  // A fresh one for each pass over [body], which counts its tables.
  SavedRun? savedRun() => savedTables == null
      ? null
      : SavedRun(savedTables,
          pool: values['--merge'] == 'pool', keepSaved: !child);

  // Counted first, the cells give progress a total from the first process
  // on. A process of another's `--processes` has its parent show progress.
  if (progress != null && !child) {
    final cells =
        await _countCells(body, parsed.filter ?? outer.filter, savedRun());
    if (cells != null) progress.plannedCells(cells);
  }
  PooledRuns? pooled;
  try {
    pooled =
        await _otherProcesses(effective, values, processes, console, progress);
  } on StateError catch (e) {
    await progress?.finish(summary: false);
    console.write('${e.message}\n');
    platform.setExitCode(1);
    return;
  }

  // Pooled, each process measures its share; the other processes measure
  // theirs with `--process-share`.
  if (pooled != null) share = processes;
  final options = parsed.options ?? outer.options;
  final shared = share > 1
      ? shareOptions(options ?? BenchmarkOptions.standard, share)
      : options;

  final outPath = values['--out'];
  // Drawn in another isolate, the display writes the console text too, so
  // the two take turns: this isolate cannot wait for it to step aside.
  final elsewhere = progress != null && progress.drawsElsewhere;
  final file =
      outPath == null ? null : platform.openOutput(outPath, echo: !elsewhere);
  final sink = file ?? outer.out ?? console;
  final StringSink out;
  if (elsewhere) {
    final through = _ThroughProgress(progress);
    out = file != null ? _Both(file, through) : outer.out ?? through;
  } else if (progress != null && progress.redraws) {
    out = _AroundProgress(sink, progress);
  } else {
    out = sink;
  }
  final tables = <Comparison>[];
  final saved = savedRun();
  final settings = BenchmarkSettings(
    options: shared,
    filter: parsed.filter ?? outer.filter,
    renderer: parsed.renderer ?? outer.renderer,
    formats: outer.formats,
    out: out,
    verify: parsed.verify || outer.verify,
    onComparison: (table) {
      tables.add(table);
      outer.onComparison?.call(table);
    },
  );
  try {
    progress?.startProcess(processes);
    await runZoned(
      () => settings.apply(() async {
        await body();
        await runDeclared();
      }),
      zoneValues: {
        runMainZoneKey: true,
        if (pooled != null) pooledRunsZoneKey: pooled,
        if (saved != null) savedRunZoneKey: saved,
        if (progress != null) runObserverKey: progress,
      },
    );
    progress?.endProcess(saved?.measuredCells ?? _cellCount(tables));
    // Where the report was measured, below its last table. A process of
    // another's `--processes` writes no tables.
    final renderer = settings.renderer;
    if (renderer != null && !child && tables.isNotEmpty) {
      if (platform.describeEnvironment() case final environment?) {
        out.write(renderer.trailer(environment));
      }
    }
    // Read before `--save` writes, which may be the same file.
    final baseline = values['--baseline'];
    final before =
        baseline == null ? null : parseComparisons(platform.readText(baseline));
    final save = values['--save'];
    if (save != null) {
      platform.writeText(
          save, [for (final t in tables) '${jsonEncode(t.toJson())}\n'].join());
    }
    if (before != null) {
      final diff = BenchmarkDiff(
        before,
        tables,
        threshold: double.parse(values['--threshold'] ?? '5') / 100,
      );
      out.write('\nCompared with $baseline:\n\n${diff.render()}');
      if (diff.regressions.isNotEmpty) platform.setExitCode(1);
    }
  } finally {
    await progress?.finish();
    if (file != null) platform.closeOutput(file);
  }
}

/// Why `--update` cannot go ahead.
final class _UpdateRefused implements Exception {
  const _UpdateRefused(this.message);

  final String message;
}

/// The tables of the `--update` file in [values]; `null` without one.
/// Only the parent of `--processes` checks where they were measured: the
/// [child] processes run on the same machine.
///
/// Throws:
/// - [_UpdateRefused] if the file cannot be read, or was measured where
///   this run's times are not comparable and `--force` is not given.
List<Comparison>? _savedTables(Map<String, String?> values, bool child) {
  final path = values['--update'];
  if (path == null) return null;
  final List<Comparison> tables;
  try {
    tables = parseComparisons(platform.readText(path));
  } on Exception catch (e) {
    throw _UpdateRefused('Cannot read --update=$path: $e');
  }
  if (child || values.containsKey('--force')) return tables;
  final changes = SavedRun(tables).environmentChanges(currentEnvironment());
  if (changes.isNotEmpty) {
    throw _UpdateRefused('Cannot update $path: the runs differ in '
        '${changes.join(', ')}, so their times are not comparable. Measure '
        'everything again, or pass --force to mix them.');
  }
  return tables;
}

/// Writes to [_sink] with [_progress] cleared first and drawn again after,
/// so tables and the progress display do not overlap on a terminal.
final class _AroundProgress implements StringSink {
  _AroundProgress(this._sink, this._progress);

  final StringSink _sink;
  final Progress _progress;

  @override
  void write(Object? object) {
    _progress.clear();
    _sink.write(object);
    _progress.redraw();
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => write('$object\n');
}

/// Writes to the console through [_progress], drawn in another isolate.
final class _ThroughProgress implements StringSink {
  _ThroughProgress(this._progress);

  final Progress _progress;

  @override
  void write(Object? object) => _progress.console('$object');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => write('$object\n');
}

/// Writes to [_first], then to [_second].
final class _Both implements StringSink {
  _Both(this._first, this._second);

  final StringSink _first, _second;

  @override
  void write(Object? object) {
    _first.write(object);
    _second.write(object);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? object = '']) => write('$object\n');
}
