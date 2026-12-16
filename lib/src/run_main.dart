// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'args.dart';
import 'comparison.dart';
import 'diff.dart';
import 'environment.dart';
import 'format.dart';
import 'formats.dart';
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
import 'version.dart';

const _runLength = 'Run length';
const _checking = 'Checking';
const _selecting = 'Selecting';
const _savedRuns = 'Saved runs';
const _output = 'Output';

/// The options every benchmark program accepts, which the runner passes on.
const programOptions = <OptionSpec>[
  OptionSpec('quick',
      abbr: 'q',
      section: _runLength,
      help: 'short runs, for trying things out'),
  OptionSpec('full',
      section: _runLength,
      help: 'long runs, for close calls and published numbers'),
  OptionSpec('processes',
      abbr: 'p',
      valueName: 'N',
      section: _runLength,
      help: 'measure in N processes, one after another, and pool their '
          'samples (default: 3 with --full, else 1)'),
  OptionSpec('samples',
      valueName: 'N',
      section: _runLength,
      help: 'timed batches per benchmark, over all processes (default: 12 '
          'with --quick, 120 with --full, else 40)'),
  OptionSpec('warmup',
      valueName: 'MS',
      section: _runLength,
      help: 'the least warmup per benchmark, in milliseconds (default: 20 '
          'with --quick, 500 with --full, else 100)'),
  OptionSpec('statistic',
      valueName: 'NAME',
      section: _runLength,
      help: 'how samples become the reported time: trimmed-mean (default), '
          'p10, median or mean'),
  OptionSpec('filter',
      abbr: 'f',
      valueName: 'REGEX',
      section: _selecting,
      help: 'only rows whose "title / suite / row" matches, ignoring case'),
  OptionSpec('list',
      abbr: 'l',
      section: _selecting,
      help: 'print the "title / suite / row" of each row --filter matches, '
          'one per line, and measure nothing'),
  OptionSpec('verify',
      section: _checking,
      help: 'fail if the rows of a suite return different results'),
  OptionSpec('baseline',
      abbr: 'b',
      valueName: 'FILE',
      section: _checking,
      help: "compare with this program's tables in FILE; exit code 1 on a "
          'regression'),
  OptionSpec('threshold',
      valueName: 'PCT',
      section: _checking,
      help: 'smallest change --baseline reports (default: 5)'),
  OptionSpec('fail-on-warning',
      section: _checking,
      help: 'exit with code 1 when a table has a warning, such as a busy '
          'machine'),
  OptionSpec('save',
      abbr: 's',
      valueName: 'FILE',
      section: _savedRuns,
      help: 'save every result as JSON lines, for --baseline, --update or '
          'diff'),
  OptionSpec('update',
      valueName: 'FILE',
      section: _savedRuns,
      help: 'measure again only the suites --filter matches and those FILE '
          "lacks, keep FILE's other cells, report them all, and save them "
          "with FILE's tables of other programs to FILE, or to --save; FILE "
          'must come from the same runtime, Dart version, operating system '
          'and processor count'),
  OptionSpec('force',
      section: _savedRuns,
      help: 'let --update use a FILE from another environment'),
  OptionSpec('out',
      abbr: 'o',
      valueName: 'FILE',
      multiple: true,
      section: _output,
      help: 'also write the tables to FILE, in the format --format or its '
          'extension names; repeat for more files'),
  OptionSpec('format',
      valueName: 'FORMAT',
      section: _output,
      help: 'text, rich, markdown, html, json, csv, gobench, or a name '
          'registered in RunSettings.formats (default: from the first --out, '
          'else rich on a terminal, else text)'),
  OptionSpec('units',
      valueName: 'UNITS',
      allowed: ['si', 'iec', 'bits'],
      section: _output,
      help: 'byte rates in si (MB/s, the default), iec (MiB/s) or bits '
          '(Mbit/s); saved runs keep bytes'),
  OptionSpec('time-unit',
      valueName: 'UNIT',
      allowed: ['auto', 'ns', 'us', 'ms', 's'],
      section: _output,
      help: 'times in auto (the largest that fits, the default), ns, us, ms '
          'or s'),
  OptionSpec('progress',
      valueName: 'MODE',
      allowed: progressModes,
      section: _output,
      help: 'how progress shows on standard error: auto (default), rich, '
          'plain or off'),
];

/// `--help` and `--version`, listed last.
const otherOptions = <OptionSpec>[
  OptionSpec('help', abbr: 'h', section: 'Other', help: 'show this help'),
  OptionSpec('version',
      abbr: 'V', section: 'Other', help: 'print the microbench version'),
];

/// The usage text of a benchmark program.
String programUsage() => '''
Usage: dart run <program> [options] [-- program arguments...]

${usageOf(const [...programOptions, ...otherOptions])}
With no arguments, options come from the MICROBENCH_ARGS environment
variable: a JSON list, or options separated by spaces.
''';

/// The text of a usage error: its message, and the value it is about.
String usageProblem(FormatException e) =>
    e.source == null ? e.message : '${e.message}: ${e.source}';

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

const _renderers = <String, Renderer>{
  'text': TextRenderer(),
  'rich': RichRenderer(),
  'markdown': MarkdownRenderer(),
  'md': MarkdownRenderer(),
  'html': HtmlRenderer(),
  'json': JsonRenderer(),
  'gobench': GoBenchRenderer(),
  'csv': CsvRenderer(),
};

/// The format name of [path]: its extension when [formats] names it, else a
/// built-in one for the common extensions, else `text`.
String formatOfPath(String path, Map<String, Renderer> formats) {
  final dot = path.lastIndexOf('.');
  final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return switch (extension) {
    '' => 'text',
    _ when formats.containsKey(extension) => extension,
    'md' => 'markdown',
    'html' || 'htm' => 'html',
    'json' || 'jsonl' => 'json',
    'csv' => 'csv',
    _ => 'text',
  };
}

/// The renderer named [format]: one of [formats], else a built-in one. The
/// built-in `rich` is colored unless `NO_COLOR` is set, and as wide as the
/// terminal when standard output goes to one (see [outputTerminal]).
///
/// Throws:
/// - [FormatException] if neither names it.
Renderer rendererNamed(String format, Map<String, Renderer> formats) =>
    formats[format] ??
    (format == 'rich' ? _richRenderer() : builtInRenderer(format)) ??
    (throw FormatException('unknown --format', format));

/// The built-in renderer named [format]; `null` if none is.
Renderer? builtInRenderer(String format) => _renderers[format];

/// Where standard output goes, for choosing how tables look: whether to a
/// terminal, whether that shows ANSI escapes, its width in columns and its
/// `TERM`; whether the run is in CI; and whether colors are allowed, as
/// `NO_COLOR` says.
typedef OutputTerminal = ({
  bool terminal,
  bool ansi,
  int columns,
  String? term,
  bool ci,
  bool color,
});

/// The zone key of an [OutputTerminal] that replaces the one standard
/// output goes to, for tests.
const outputTerminalZoneKey = #microbench.outputTerminal;

/// The terminal standard output goes to (see `outputTerminal` in
/// `platform_io.dart`), or the one a test gives [outputTerminalZoneKey].
OutputTerminal outputTerminal() =>
    Zone.current[outputTerminalZoneKey] as OutputTerminal? ??
    platform.outputTerminal();

/// The renderer of tables on standard output when no option or setting
/// picks one: a [RichRenderer] when it goes to a terminal that shows ANSI
/// escapes, is not `dumb` and is not in CI, as wide as the terminal and
/// colored unless `NO_COLOR` is set; `null` otherwise, for plain text.
RichRenderer? terminalRenderer() {
  final t = outputTerminal();
  return t.terminal && t.ansi && t.term != 'dumb' && !t.ci
      ? RichRenderer(color: t.color, width: t.columns)
      : null;
}

/// The renderer of `--format=rich`: colored unless `NO_COLOR` is set, and
/// as wide as the terminal when standard output goes to one.
RichRenderer _richRenderer() {
  final t = outputTerminal();
  return RichRenderer(color: t.color, width: t.terminal ? t.columns : null);
}

/// How a run shows [diff], its comparison with the `--baseline` file at
/// [path], after a report that [renderer] writes. A text or Markdown
/// report, which people read, is followed by the comparison in its own
/// format. A report that other tools read, such as JSON or CSV, or one in
/// a format of the program's own, or unknown ([renderer] `null`), would no
/// longer parse with text after it: the comparison then goes `aside`, as
/// text, to standard error.
({String text, bool aside}) baselineComparison(
        BenchmarkDiff diff, String path, Renderer? renderer) =>
    switch (renderer) {
      MarkdownRenderer() => (
          text: '\nCompared with `$path`:\n\n${diff.renderMarkdown()}',
          aside: false,
        ),
      TextRenderer() || RichRenderer() => (
          text: '\nCompared with $path:\n\n${diff.render()}',
          aside: false,
        ),
      _ => (text: '\nCompared with $path:\n\n${diff.render()}', aside: true),
    };

/// The value of the option [name] in [args] as a whole number of at least
/// 1; `null` if not given.
///
/// Throws:
/// - [FormatException] if it is not.
int? _positive(ParsedArgs args, String name) {
  final text = args[name];
  if (text == null) return null;
  final n = int.tryParse(text);
  if (n == null || n < 1) throw FormatException('invalid --$name', text);
  return n;
}

/// The settings that [args] ask for. The renderer is the one `--format`
/// names, or, with `--out` only, the one the first file's extension names.
/// `--samples`, `--warmup` and `--statistic` apply to the preset that
/// `--quick` or `--full` names, else to [base], else to the standard
/// options.
///
/// Throws:
/// - [FormatException] if `--format`, `--filter`, `--threshold`,
///   `--samples`, `--warmup` or `--statistic` is invalid.
RunSettings _settings(
  ParsedArgs args,
  Map<String, Renderer> formats, {
  MeasureOptions? base,
}) {
  final outs = args.all('out');
  final format = args['format'] ??
      (outs.isEmpty ? null : formatOfPath(outs.first, formats));
  final renderer = format == null ? null : rendererNamed(format, formats);
  if (double.tryParse(args['threshold'] ?? '5') == null) {
    throw FormatException('invalid --threshold', args['threshold']);
  }
  final preset = args.has('full')
      ? MeasureOptions.full
      : args.has('quick')
          ? MeasureOptions.quick
          : null;
  final label = args['statistic'];
  final statistic = label == null ? null : Statistic.byLabel(label);
  if (label != null && statistic == null) {
    throw FormatException('unknown --statistic', label);
  }
  final samples = _positive(args, 'samples');
  final warmup = _positive(args, 'warmup');
  final from = preset ?? base ?? MeasureOptions.standard;
  final (:bytes, :time) = unitsOf(args);
  return RunSettings(
    options: statistic == null && samples == null && warmup == null
        ? preset
        : from.copyWith(
            statistic: statistic,
            samples: samples,
            // Fewer samples than rounds would still take one per round.
            rounds: samples == null ? null : math.min(from.rounds, samples),
            warmup: warmup == null ? null : Duration(milliseconds: warmup),
          ),
    filter: switch (args['filter']) {
      final f? => RegExp(f, caseSensitive: false),
      _ => null
    },
    renderer: renderer,
    formats: formats,
    verify: args.has('verify'),
    units: bytes,
    timeUnit: time,
  );
}

/// Checks the options of [args] that a program checks before it measures,
/// with the built-in formats only.
///
/// Throws:
/// - [FormatException] if one is invalid.
void checkProgramArgs(ParsedArgs args) => _settings(args, const {});

/// The units that `--units` and `--time-unit` in [args] name; `null` for
/// each not given.
({ByteUnits? bytes, TimeUnit? time}) unitsOf(ParsedArgs args) => (
      bytes: switch (args['units']) {
        final u? => ByteUnits.values.byName(u),
        _ => null
      },
      time: switch (args['time-unit']) {
        final t? => TimeUnit.values.byName(t),
        _ => null
      },
    );

/// Refuses `--baseline` and `--update` where files cannot be read: on the
/// web, unless [readsFiles]. With `--list`, which measures nothing, neither
/// reads its file.
///
/// Throws:
/// - [FormatException] if [args] give either without [readsFiles].
void checkReadable(ParsedArgs args, {required bool readsFiles}) {
  if (readsFiles || args.has('list')) return;
  if (args.has('baseline')) {
    throw const FormatException('--baseline reads a file, which needs '
        'dart:io; on the web, run the program with the microbench runner, '
        'which compares it for the program');
  }
  if (args.has('update')) {
    throw const FormatException('--update reads a file, which needs dart:io; '
        'on the web, measure every suite again with --save');
  }
}

/// The zone key of the share that a process of another's `--processes`
/// measures, as the text of `MICROBENCH_PROCESS_SHARE`, for tests.
const processShareZoneKey = #microbench.processShare;

/// `MICROBENCH_PROCESS_SHARE` for programs compiled for the web, which read
/// no environment variables and cannot start themselves again: set by the
/// `microbench` runner, which starts and pools their processes with
/// `--processes` (see `runBenchmarks`).
const _definedShare = String.fromEnvironment('microbench.share');

/// `MICROBENCH_PROGRESS` for programs compiled for the web: set with
/// [_definedShare], so that each process reports its progress to the runner.
const _definedProgress = bool.fromEnvironment('microbench.progress');

/// How many processes this one splits each measurement with: the share a
/// process of `--processes` gets from its parent in the
/// `MICROBENCH_PROCESS_SHARE` environment variable, or on the web from the
/// runner; `null` in any other process.
///
/// Throws:
/// - [FormatException] if it is not a whole number of at least 1.
int? _processShare() {
  final text = Zone.current[processShareZoneKey] as String? ??
      platform.processShare() ??
      (_definedShare.isEmpty ? null : _definedShare);
  if (text == null) return null;
  final n = int.tryParse(text);
  if (n == null || n < 1) {
    throw FormatException('invalid MICROBENCH_PROCESS_SHARE', text);
  }
  return n;
}

/// [options] for one of [processes] processes that measure together: the
/// samples, rounds and time cap are split between them, so pooling them
/// takes as many samples as one process would, in about the same time.
/// Every process gets at least 2 rounds when [options] has 2 or more.
MeasureOptions shareOptions(MeasureOptions options, int processes) {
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
const _reportOnly = {
  'out',
  'save',
  'baseline',
  'threshold',
  'fail-on-warning',
  'force',
  'format',
  'processes',
  'progress',
  'units',
  'time-unit',
};

/// The arguments for another process of `--processes`: the options of
/// [args] but [_reportOnly], measuring in one process, saving to [save]
/// when given, then the program's own arguments.
List<String> otherProcessArgs(ParsedArgs args, {String? save}) => [
      ...args.canonical(except: _reportOnly),
      '--processes=1',
      '--format=json',
      if (save != null) '--save=$save',
      ...args.rest,
    ];

/// The processes a run of [args] measures in: `--processes`, else 3 with
/// `--full`, else 1.
///
/// Throws:
/// - [FormatException] if `--processes` is not a whole number of at least
///   1.
int processesOf(ParsedArgs args) =>
    _positive(args, 'processes') ?? (args.has('full') ? 3 : 1);

/// The zone key of a function that replaces starting this program again
/// for `--processes` (see `runAgain` in `platform_io.dart`), for tests. It
/// gets the arguments, the share of the measurement the process takes, and,
/// when progress is shown, a function for the process's state lines.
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

/// The cells in [tables]: rows times columns, per suite.
int cellCount(List<Comparison> tables) => [
      for (final t in tables)
        for (final g in t.suites) g.rows.length * t.columns.length,
    ].fold(0, (a, b) => a + b);

/// Passes [onRows] the rows that [body] and the benchmarks it declares
/// would measure with [filter] and [saved], found without measuring them:
/// [body] runs with its tables and prints discarded, every builder for
/// column 0 is called once, and no hook runs. `false` when [body] measured
/// something itself, which stopped it (see [CountingStopped]).
Future<bool> _planRows(
  FutureOr<void> Function() body,
  RegExp? filter,
  SavedRun? saved,
  PlannedRows onRows,
) async {
  final settings = RunSettings(filter: filter, out: StringBuffer());
  try {
    await runZoned(
      () => countingDeclared(() => settings.apply(() async {
            await body();
            await runDeclared();
          })),
      zoneValues: {
        microbenchZoneKey: true,
        plannedRowsZoneKey: onRows,
        if (saved != null) savedRunZoneKey: saved,
      },
      zoneSpecification: ZoneSpecification(print: (_, __, ___, ____) {}),
    );
  } on CountingStopped {
    return false;
  }
  return true;
}

/// The cells that [body] and the benchmarks it declares would measure with
/// [filter] and [saved], counted without measuring them (see [_planRows]).
/// `null` when [body] throws or measures something itself.
Future<int?> _countCells(
  FutureOr<void> Function() body,
  RegExp? filter,
  SavedRun? saved,
) async {
  var cells = 0;
  try {
    final found = await _planRows(body, filter, saved,
        (_, __, rows, columns) => cells += rows.length * columns);
    return found ? cells : null;
  } on Object {
    return null;
  }
}

/// Writes to [out] the path of every row that [body] and the benchmarks it
/// declares would measure with [filter], one per line, without measuring
/// them (see [_planRows]). When [body] measures something itself, the list
/// stops there and says so.
Future<void> _listRows(
  FutureOr<void> Function() body,
  RegExp? filter,
  StringSink out,
) async {
  final lines = StringBuffer();
  final found = await _planRows(body, filter, null, (title, suite, rows, _) {
    for (final row in rows) {
      lines.writeln(rowPath(title, suite, row));
    }
  });
  if (!found) {
    lines.writeln('microbench: the program measures outside a table here, '
        'so the list stops');
  }
  out.write(lines);
}

/// The display `--progress` asks for, or `null` for none. A rich or line
/// display on a real terminal is drawn by another isolate, whose clock
/// keeps moving while a synchronous benchmark holds this one.
///
/// Throws:
/// - [FormatException] if `--progress` is invalid.
Future<Progress?> _progress(
  ParsedArgs args,
  MeasureOptions options,
  int processes,
) async {
  final flag = args['progress'] ?? 'auto';
  final test = Zone.current[progressZoneKey] as ProgressPlatform?;
  final ProgressPlatform io = test ??
      // coverage:ignore-start
      // Only in a real run; tests set progressZoneKey.
      (
        terminal: platform.progressTerminal(),
        sink: platform.progressSink(),
        clock: platform.progressClock(),
        child: platform.isProgressChild() || _definedProgress,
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
  final preset = args.has('full')
      ? 'full'
      : args.has('quick')
          ? 'quick'
          : 'standard';
  final label = [
    preset,
    if (processes > 1) '$processes processes',
    options.statistic.label.replaceAll('-', ' '),
  ].join(mode == ProgressMode.rich ? ' · ' : ', ');
  final drawn = mode == ProgressMode.rich;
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

/// The display `--progress` in [args] asks for while the `microbench`
/// runner measures a program on the web in [processes] processes and pools
/// them (see `runBenchmarks`); `null` for none.
///
/// Throws:
/// - [FormatException] if an option of [args] is invalid.
Future<Progress?> pooledProgress(ParsedArgs args, int processes) => _progress(
    args,
    _settings(args, const {}).options ?? MeasureOptions.standard,
    processes);

/// The cells of the other processes of `--processes`, measured one after
/// another before this one, and the most memory any of them held; `null`
/// with one process, or on the web, where a program cannot start itself
/// (said on [console] when `--processes` was given). [progress] shows how
/// they are doing.
Future<({PooledRuns runs, int? peak})?> _otherProcesses(
  ParsedArgs args,
  int processes,
  StringSink console,
  Progress? progress,
) async {
  if (processes < 2) return null;
  if (!platform.canRunAgain()) {
    // coverage:ignore-start
    // Only on the web, which the node and wasm tests cover.
    if (args.has('processes')) {
      console.write('--processes needs a native runtime; measuring in one '
          'process.\n');
    }
    return null;
    // coverage:ignore-end
  }
  final runAgain = Zone.current[runAgainZoneKey] as Future<String> Function(
          List<String> args,
          int share,
          void Function(String json)? onProgress)? ??
      // coverage:ignore-start
      // Only in a real run, which the --processes tests start as separate
      // processes, out of reach of in-process coverage.
      (args, share, onProgress) =>
          platform.runAgain(args, share: share, onProgress: onProgress);
  // coverage:ignore-end
  final runs = <List<Comparison>>[];
  int? peak;
  final other = otherProcessArgs(args);
  final stop =
      progress == null ? null : platform.everyQuarterSecond(progress.tick);
  try {
    for (var i = 1; i < processes; i++) {
      progress?.startProcess(i);
      final (:tables, peak: own) =
          _sent(await runAgain(other, processes, progress?.childLine));
      progress?.endProcess(cellCount(tables));
      runs.add(tables);
      peak = _larger(peak, own);
    }
  } finally {
    stop?.call();
  }
  return (runs: PooledRuns(runs), peak: peak);
}

/// What a process of another's `--processes` writes after its tables: the
/// most memory it held, in bytes.
const _peakLine = '#microbench:peak ';

/// The tables and peak memory (see [_peakLine]) in what a process of
/// another's `--processes` wrote.
({List<Comparison> tables, int? peak}) _sent(String output) {
  int? peak;
  final tables = StringBuffer();
  for (final line in const LineSplitter().convert(output)) {
    if (line.startsWith(_peakLine)) {
      peak = int.tryParse(line.substring(_peakLine.length));
    } else {
      tables.writeln(line);
    }
  }
  return (tables: Comparison.parseAll(tables.toString()), peak: peak);
}

/// The larger of [a] and [b], either of which may be unknown.
int? _larger(int? a, int? b) =>
    a == null ? b : (b == null ? a : math.max(a, b));

/// [table] with [peak], the most memory the program held, in bytes, as the
/// `peakRss` of its environment.
Comparison _withPeak(Comparison table, int peak) => Comparison(
      columns: table.columns,
      title: table.title,
      suiteHeader: table.suiteHeader,
      rowHeader: table.rowHeader,
      metric: table.metric,
      baseline: table.baseline,
      alpha: table.alpha,
      environment: {...table.environment, 'peakRss': '$peak'},
      suites: table.suites,
    );

/// The settings of [args], by default the options the program was started
/// with (see [effectiveArgs]); the defaults when there are none, or when
/// they are malformed (the runner rejects malformed options itself, so the
/// program was started some other way).
RunSettings environmentSettings([List<String>? args]) {
  try {
    final parsed = parseArgs(args ?? effectiveArgs(const []),
        const [...programOptions, ...otherOptions]);
    return _settings(parsed, const {});
  } on FormatException {
    // Malformed: the defaults.
    return const RunSettings();
  }
}

/// Runs a benchmark program's [body] with the options in [args], the
/// command line given to `main`, and then the `benchmark`s it declared.
///
/// ```dart
/// void main(List<String> args) => microbench(args, () {
///   suite('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// });
/// ```
///
/// Every `compareTable` and `benchmark` inside [body] picks up the options
/// unless its own arguments say otherwise; `dart run microbench help` lists
/// them. Settings that [args] leave out come from an enclosing
/// [RunSettings.apply].
///
/// A plain `void main()` needs no `microbench` when started by
/// `dart run microbench`, which passes the options in the
/// `MICROBENCH_ARGS` environment variable. `microbench` is what makes
/// `dart run my_benchmark.dart --quick` work too, and what writes files.
///
/// With `--processes=N` (by default 3 with `--full`), the program first
/// runs itself N-1 more times, one after another, and every cell pools the
/// samples of all N processes (see `Measurement.pooled`); only this process
/// writes tables and files.
///
/// With `--update=FILE`, only the suites that `--filter` matches and those
/// FILE lacks are measured; every other suite shows FILE's cells, so the
/// program writes its whole report, its own text included, and saves it to
/// FILE, or to `--save` when given. A suite measured again replaces FILE's
/// cells. FILE must come from the same runtime, Dart version, operating
/// system and processor count, unless `--force` is given; otherwise, as
/// when FILE cannot be read, nothing is measured and the exit code is 1.
///
/// FILE, like the file of `--baseline`, may hold the tables of several
/// programs, as the `microbench` runner saves them. The program uses only
/// its own: those saved with its name (see `runnerProgram`), or else those
/// with the titles it measures. `--update` saves FILE's other tables too,
/// and refuses a file of several programs when this one has no name.
///
/// The tables stream to standard output and the first `--out` as they are
/// measured; every other `--out` is written when the run ends. When
/// `--format` or `--out` picks the renderer, each report ends with its
/// `Renderer.trailer`: in Markdown and HTML, a line naming the number of
/// logical processors, the operating system and the Dart version (see
/// `describeEnvironment`).
///
/// With `--list`, nothing is measured and no hook runs: [body] runs with its
/// tables and output discarded, and the `title / suite / row` of every row
/// `--filter` matches is written instead, one per line.
///
/// On the web, `--out` and `--save` print their files between marker lines
/// for the `microbench` runner to write (see `frame`), `--update` needs
/// `dart:io`, and `--baseline` and `--processes` need the runner, which
/// compares the run, or starts the processes and pools them, itself. An
/// invalid option prints the usage and sets exit code 64; a regression
/// against `--baseline` sets exit code 1.
///
/// {@category Measuring}
Future<void> microbench(
    List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final outer = RunSettings.current;
  ParsedArgs command;
  RunSettings parsed;
  int processes;
  int? share;
  Progress? progress;
  try {
    command = parseArgs(
        effectiveArgs(args), const [...programOptions, ...otherOptions]);
    if (command.has('help')) {
      console.write(programUsage());
      return;
    }
    if (command.has('version')) {
      console.write('microbench $packageVersion\n');
      return;
    }
    checkReadable(command, readsFiles: platform.readsFiles());
    parsed = _settings(command, outer.formats, base: outer.options);
    processes = processesOf(command);
    share = _processShare();
    progress = command.has('list')
        ? null
        : await _progress(
            command,
            parsed.options ?? outer.options ?? MeasureOptions.standard,
            processes);
  } on FormatException catch (e) {
    console.write('microbench: ${usageProblem(e)}\n\n${programUsage()}');
    platform.setExitCode(64);
    return;
  }
  if (command.has('list')) {
    return _listRows(body, parsed.filter ?? outer.filter, outer.out ?? console);
  }
  final child = share != null;
  final program = runnerProgram();
  final ({List<Comparison> all, List<Comparison> own})? savedTables;
  try {
    savedTables = _savedTables(command, child, program);
  } on _UpdateRefused catch (e) {
    await progress?.finish(summary: false);
    console.write('${e.message}\n');
    platform.setExitCode(1);
    return;
  }
  // A fresh one for each pass over [body], which counts its tables.
  SavedRun? savedRun() =>
      savedTables == null ? null : SavedRun(savedTables.own, keepSaved: !child);

  // Counted first, the cells give progress a total from the first process
  // on. A process of another's `--processes` has its parent show progress.
  if (progress != null && !child) {
    final cells =
        await _countCells(body, parsed.filter ?? outer.filter, savedRun());
    if (cells != null) progress.plannedCells(cells);
  }
  PooledRuns? pooled;
  int? othersPeak;
  try {
    final others = await _otherProcesses(command, processes, console, progress);
    pooled = others?.runs;
    othersPeak = others?.peak;
  } on StateError catch (e) {
    await progress?.finish(summary: false);
    console.write('${e.message}\n');
    platform.setExitCode(1);
    return;
  }

  // Pooled, each process measures its share; the other processes get
  // theirs from this one.
  final measuredShare = pooled != null ? processes : share ?? 1;
  final options = parsed.options ?? outer.options;
  final shared = measuredShare > 1
      ? shareOptions(options ?? MeasureOptions.standard, measuredShare)
      : options;

  final outs = command.all('out');
  // Drawn in another isolate, the display writes the console text too, so
  // the two take turns: this isolate cannot wait for it to step aside.
  final elsewhere = progress != null && progress.drawsElsewhere;
  final file =
      outs.isEmpty ? null : platform.openOutput(outs.first, echo: !elsewhere);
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
  // The comparison with `--baseline`, when it goes to standard error.
  String? aside;
  final settings = RunSettings(
    options: shared,
    filter: parsed.filter ?? outer.filter,
    // Rich on a terminal that shows ANSI escapes, when nothing picks a
    // format and the tables go to standard output.
    renderer: parsed.renderer ??
        outer.renderer ??
        (outer.out == null ? terminalRenderer() : null),
    formats: outer.formats,
    out: out,
    verify: parsed.verify || outer.verify,
    units: parsed.units ?? outer.units,
    timeUnit: parsed.timeUnit ?? outer.timeUnit,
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
        microbenchZoneKey: true,
        if (pooled != null) pooledRunsZoneKey: pooled,
        if (saved != null) savedRunZoneKey: saved,
        if (progress != null) runObserverKey: progress,
      },
    );
    progress?.endProcess(saved?.measuredCells ?? cellCount(tables));
    // The most memory the program held, saved with its last table. A
    // process of another's `--processes` sends this one its own.
    final peak = _larger(platform.peakMemory(), othersPeak);
    if (child) {
      if (peak != null) out.write('$_peakLine$peak\n');
    } else if (peak != null && tables.isNotEmpty) {
      tables.last = _withPeak(tables.last, peak);
    }
    // Notes on where the report was measured, then the machine, below its
    // last table. A process of another's `--processes` writes no tables.
    final environment = measuredOn(tables);
    final renderer = settings.renderer ?? const TextRenderer();
    if (!child) {
      out.write(renderer.notes(notesOf(tables)));
      if (environment != null) out.write(renderer.trailer(environment));
    }
    for (final path in outs.skip(1)) {
      final format = command.has('format')
          ? parsed.renderer!
          : rendererNamed(formatOfPath(path, outer.formats), outer.formats);
      platform.writeText(path, renderReport(tables, format, environment));
    }
    // Read before `--save` writes, which may be the same file. Only this
    // program's tables: the file may hold those of others.
    final baseline = command['baseline'];
    final titles = {for (final t in tables) t.title};
    final before = baseline == null
        ? null
        : [
            for (final t in Comparison.parseAll(platform.readText(baseline)))
              if (isProgramTable(t, program, titles.contains(t.title))) t,
          ];
    final save = command['save'] ?? command['update'];
    if (save != null) {
      final saved = savedTables == null
          ? tables
          : replaceProgramTables(savedTables.all, tables, program);
      platform.writeText(
          save, [for (final t in saved) '${jsonEncode(t.toJson())}\n'].join());
    }
    if (before != null) {
      final diff = BenchmarkDiff(
        before,
        tables,
        threshold: double.parse(command['threshold'] ?? '5') / 100,
      );
      final (:text, aside: toError) =
          baselineComparison(diff, baseline!, renderer);
      if (toError) {
        aside = text;
      } else {
        out.write(text);
      }
      if (diff.regressions.isNotEmpty) platform.setExitCode(1);
    }
    if (command.has('fail-on-warning') &&
        tables.any((t) => t.warnings.isNotEmpty)) {
      platform.setExitCode(1);
    }
  } finally {
    await progress?.finish();
    if (file != null) platform.closeOutput(file);
    // After the display, which draws on standard error.
    if (aside != null) platform.standardError().write(aside);
  }
}

/// [tables] rendered whole by [renderer], ending with its notes (see
/// [notesOf]) and its trailer for [environment], if known.
String renderReport(
    List<Comparison> tables, Renderer renderer, String? environment) {
  final text = StringBuffer();
  for (final table in tables) {
    text.write(renderer.render(table));
  }
  text.write(renderer.notes(notesOf(tables)));
  if (environment != null) text.write(renderer.trailer(environment));
  return text.toString();
}

/// Why `--update` cannot go ahead.
final class _UpdateRefused implements Exception {
  const _UpdateRefused(this.message);

  final String message;
}

/// The tables of the `--update` file in [args]: `all` of them, and the
/// `own` tables of [program] (see [isProgramTable]); `null` without the
/// option. Only the parent of `--processes` checks where they were
/// measured, all of them, since it saves them all: the [child] processes
/// run on the same machine.
///
/// Throws:
/// - [_UpdateRefused] if the file cannot be read, holds the tables of
///   several programs while this one has no name, or was measured where
///   this run's times are not comparable and `--force` is not given.
({List<Comparison> all, List<Comparison> own})? _savedTables(
    ParsedArgs args, bool child, String? program) {
  final path = args['update'];
  if (path == null) return null;
  final List<Comparison> all;
  try {
    all = Comparison.parseAll(platform.readText(path));
  } on Exception catch (e) {
    throw _UpdateRefused('Cannot read --update=$path: $e');
  }
  // Without a name, the tables of other programs with the same titles, or
  // none, would pass for this one's and be replaced.
  if (program == null &&
      {for (final t in all) t.environment['program']}.nonNulls.length > 1) {
    throw _UpdateRefused('Cannot update $path: it holds the tables of '
        'several programs, and this one has no name to find its own. Update '
        'it through the runner: dart run microbench --update=$path PROGRAM');
  }
  // Every table without a name may be this program's: its titles are not
  // known before it measures. Saving and --baseline match those by title
  // (see replaceProgramTables), once the titles are known.
  final own = [
    for (final t in all)
      if (isProgramTable(t, program, true)) t,
  ];
  if (child || args.has('force')) return (all: all, own: own);
  final changes = SavedRun(all).environmentChanges(currentEnvironment());
  if (changes.isNotEmpty) {
    throw _UpdateRefused('Cannot update $path: the runs differ in '
        '${changes.join(', ')}, so their times are not comparable. Measure '
        'everything again, or pass --force to mix them.');
  }
  return (all: all, own: own);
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
