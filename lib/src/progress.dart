// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Progress reporting for `microbench`: what is being measured, and how long is
/// left, on standard error.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'format.dart';
import 'observer.dart';
import 'statistic.dart';

/// How progress is shown (see `--progress`).
enum ProgressMode {
  /// A panel redrawn in place, for terminals that understand ANSI escapes;
  /// one line rewritten in place when the panel does not fit.
  rich,

  /// Lines appended as cells finish, for logs and CI.
  plain,

  /// Nothing.
  off,

  /// State lines for the parent of a `--processes` run, never shown.
  child,
}

/// The values `--progress` accepts.
const progressModes = ['auto', 'rich', 'plain', 'off'];

/// The mode that `--progress=[flag]` asks for, given where standard error
/// goes.
///
/// `auto` is [ProgressMode.off] on the web, where progress would mix with
/// the tables; [ProgressMode.plain] when standard error is not a terminal,
/// has no ANSI escapes or has [term] `dumb`, or when [ci] is set; otherwise
/// [ProgressMode.rich].
///
/// Throws:
/// - [FormatException] if [flag] is not one of [progressModes].
ProgressMode selectProgressMode(
  String flag, {
  required bool web,
  required bool terminal,
  required bool ansi,
  required String? term,
  required bool ci,
}) =>
    switch (flag) {
      'auto' when web => ProgressMode.off,
      'auto' when !terminal || !ansi || term == 'dumb' || ci =>
        ProgressMode.plain,
      'auto' || 'rich' => ProgressMode.rich,
      'plain' => ProgressMode.plain,
      'off' => ProgressMode.off,
      _ => throw FormatException('invalid --progress', flag),
    };

/// What one benchmark of the current cell is doing.
enum Phase {
  /// Not started yet.
  waiting,

  /// Running its setup and first run.
  opening,

  /// Warming up.
  warming,

  /// Warmed up, or between rounds.
  paused,

  /// Recording samples now.
  measuring,

  /// Measured.
  done,
}

/// One benchmark of the cell being measured.
final class BenchProgress {
  /// Creates the state of the benchmark [name].
  BenchProgress(this.name);

  /// The row name.
  final String name;

  /// What it is doing.
  Phase phase = Phase.waiting;

  /// The first and the best time per run seen in warmup, in microseconds.
  double? firstWarm, bestWarm;

  /// How long warmup took, in microseconds; 0 until it ends.
  double warmMicros = 0;

  /// The samples recorded so far.
  final samples = <double>[];

  /// Samples recorded, when known only from a child process.
  int? _taken;

  /// The time per run so far, when known only from a child process.
  double? _estimate;

  /// The spread of the samples, when known only from a child process.
  double? _spread;

  /// Samples recorded so far.
  int get taken => _taken ?? samples.length;

  /// The [statistic] of the samples so far, in microseconds per run;
  /// `null` before the first.
  double? estimate(Statistic statistic) {
    if (samples.isEmpty) return _estimate;
    return statistic.of(List.of(samples)..sort());
  }

  /// How much the samples so far vary: half their interquartile range,
  /// as a fraction of their median; `null` before the fourth.
  double? spread() {
    if (samples.isEmpty) return _spread;
    if (samples.length < 4) return null;
    final sorted = List.of(samples)..sort();
    double at(double q) => sorted[((sorted.length - 1) * q).round()];
    return (at(0.75) - at(0.25)) / 2 / at(0.5);
  }

  /// This state as JSON, for the parent process.
  Map<String, Object?> toJson(Statistic statistic) => {
        'n': name,
        'p': phase.index,
        if (firstWarm != null) 'f': firstWarm,
        if (bestWarm != null) 'b': bestWarm,
        'w': warmMicros,
        'k': taken,
        if (estimate(statistic) case final e?) 'e': e,
        if (spread() case final s?) 's': s,
      };

  /// The state [json] describes, from a child process.
  static BenchProgress fromJson(Map<String, Object?> json) =>
      BenchProgress(json['n']! as String)
        ..phase = Phase.values[(json['p']! as num).toInt()]
        ..firstWarm = (json['f'] as num?)?.toDouble()
        ..bestWarm = (json['b'] as num?)?.toDouble()
        ..warmMicros = (json['w']! as num).toDouble()
        .._taken = (json['k']! as num).toInt()
        .._estimate = (json['e'] as num?)?.toDouble()
        .._spread = (json['s'] as num?)?.toDouble();
}

/// Everything the progress display shows.
final class ProgressState {
  /// Creates the state of a run of [processes] processes, described by
  /// [label] (such as `full · 3 processes · trimmed mean`).
  ProgressState(this.label, this.processes);

  /// The settings, for the header.
  final String label;

  /// Processes in the run.
  final int processes;

  /// The process measuring now, from 1.
  int process = 1;

  /// The table, suite and column of the cell being measured.
  String? title, suite, column;

  /// The benchmarks of the cell being measured.
  List<BenchProgress> benches = const [];

  /// The current round, from 0, and the rounds and samples per round.
  int round = 0, rounds = 0, perRound = 0;

  /// Whether the current round visits the benchmarks in reverse.
  bool reversed = false;

  /// Cells measured in the current process.
  int cells = 0;

  /// The name of the cell measured last.
  String? lastCell;

  /// Cells per process: counted before the first process starts, when the
  /// program could be counted, and set by the first process to finish.
  int? totalCells;

  /// How long each finished process took, in microseconds.
  final processMicros = <double>[];

  /// When each cell of the first process ended, in microseconds from its
  /// start. Every process measures the same cells in the same order, so
  /// this tells how long the rest of a later one should take.
  final firstCellEnds = <double>[];

  /// When the last cell of the current process ended, in microseconds
  /// from its start; 0 before the first.
  double cellEnd = 0;

  /// When the benchmarks being measured should be done, planned once they
  /// have warmed up, in microseconds from the start of the current
  /// process; `null` until then.
  double? planEnd;

  /// The cells of the benchmarks being measured that are done. They are
  /// measured together and done one after another at the end, so the
  /// others are measured already.
  int benchesDone = 0;

  /// Cells of the benchmarks being measured that are not done yet.
  int get pending => math.max(0, benches.length - benchesDone);

  /// The cell being measured: `title / suite / column`.
  String get where => [
        if (title != null) title!,
        if (suite != null) suite!,
        if (column != null) column!,
      ].join(' / ');

  /// The cell state as JSON, for the parent process, [now] microseconds
  /// into the current process. [planEnd] goes as how long the measuring
  /// should still take (`L`), which the parent counts from when it reads
  /// it: the two processes started at different times.
  Map<String, Object?> toJson(Statistic statistic, [double now = 0]) => {
        if (planEnd case final end?) 'L': end - now,
        'm': benchesDone,
        if (title != null) 't': title,
        if (suite != null) 'g': suite,
        if (column != null) 'c': column,
        'b': [for (final b in benches) b.toJson(statistic)],
        'r': round,
        'R': rounds,
        'q': perRound,
        'v': reversed,
        'n': cells,
        if (lastCell != null) 'd': lastCell,
      };

  /// Takes over the cell state in [json], sent by a child process, read
  /// [now] microseconds into the current process.
  void apply(Map<String, Object?> json, [double now = 0]) {
    final left = (json['L'] as num?)?.toDouble();
    planEnd = left == null ? null : now + left;
    benchesDone = (json['m'] as num?)?.toInt() ?? 0;
    title = json['t'] as String?;
    suite = json['g'] as String?;
    column = json['c'] as String?;
    benches = [
      for (final b in json['b']! as List<Object?>)
        BenchProgress.fromJson(b! as Map<String, Object?>),
    ];
    round = (json['r']! as num).toInt();
    rounds = (json['R']! as num).toInt();
    perRound = (json['q']! as num).toInt();
    reversed = json['v']! as bool;
    cells = (json['n']! as num).toInt();
    lastCell = json['d'] as String?;
  }
}

/// Microseconds left in the run, [processMicros] into the current process:
/// what is left of it, plus the processes left at the average time of the
/// finished ones; `null` while the number of cells is unknown, and in the
/// first process until its first cell is done.
///
/// What is left of a later process follows how long each cell took in the
/// first ([ProgressState.firstCellEnds]), scaled by how this process
/// compares so far. So a slow cell counts down like any other, instead of
/// slowing the pace of every cell left; and the estimate never drops below
/// the cells after the current one.
///
/// In the first process, with no profile yet, every later process takes
/// as long as this one should. Once the benchmarks being measured have
/// warmed up, they should be done when planned
/// ([ProgressState.planEnd]); the cells after them go at the pace of the
/// cells done so far, or before the first, at the planned pace of these.
/// Otherwise the cells left go at the pace of the cells done so far, less
/// the time already spent in the current one, but never below the cells
/// after it.
double? remainingMicros(ProgressState state, double processMicros) {
  final total = state.totalCells;
  final finished = state.processMicros;
  if (total == null) return null;
  final cells = math.min(state.cells, total);
  if (finished.isEmpty) {
    final planEnd = state.planEnd;
    final pending = state.pending;
    if (planEnd != null && planEnd > 0) {
      final pace = cells > 0 && state.cellEnd > 0
          ? state.cellEnd / cells
          : planEnd / math.max(1, state.benches.length);
      final here = math.max(0.0, planEnd - processMicros) +
          math.max(0, total - cells - pending) * pace;
      return here + (state.processes - state.process) * (processMicros + here);
    }
    if (cells == 0 || state.cellEnd <= 0) return null;
    final pace = state.cellEnd / cells;
    final inCell = processMicros - state.cellEnd;
    final here = math.max(
      (total - cells) * pace - inCell,
      math.max(0, total - cells - math.max(1, pending)) * pace,
    );
    return here + (state.processes - state.process) * (processMicros + here);
  }
  final perProcess = finished.reduce((a, b) => a + b) / finished.length;
  final later = (state.processes - state.process) * perProcess;
  final ends = state.firstCellEnds;
  if (ends.length != total || ends.last <= 0) {
    // No profile: the cells left at this process's pace so far.
    final pace = cells > 0 ? processMicros / cells : perProcess / total;
    return (total - cells) * pace + later;
  }
  final scale = cells > 0 && ends[cells - 1] > 0
      ? state.cellEnd / ends[cells - 1]
      : perProcess / ends.last;
  final afterThis = cells < total ? ends.last - ends[cells] : 0.0;
  final here = math.max(ends.last * scale - processMicros, afterThis * scale);
  return math.max(0.0, here) + later;
}

/// [micros] as `m:ss`, or `h:mm:ss` from an hour.
String formatElapsed(double micros) {
  final s = (micros / 1e6).floor();
  final ss = (s % 60).toString().padLeft(2, '0');
  if (s < 3600) return '${s ~/ 60}:$ss';
  final mm = ((s ~/ 60) % 60).toString().padLeft(2, '0');
  return '${s ~/ 3600}:$mm:$ss';
}

/// [micros] left as `about 21 min` or `about 45 s`.
String formatRemaining(double micros) {
  final s = micros / 1e6;
  if (s < 90) return 'about ${math.max(1, s.round())} s';
  return 'about ${(s / 60).round()} min';
}

/// The prefix of a state line from a child process.
const childLinePrefix = '\u0001microbench-progress ';

/// What `microbench` tells a progress display: a [ProgressReporter] drawing
/// in this isolate, or [ProgressMessages] for one drawing in another.
abstract interface class Progress implements RunObserver {
  /// Whether the display draws over what it drew before.
  bool get redraws;

  /// Whether the display is drawn in another isolate, which then also
  /// writes the console text ([console]), so the two take turns.
  bool get drawsElsewhere;

  /// Each process will measure [cells] cells, as counted before the first.
  void plannedCells(int cells);

  /// Process [process] (from 1) starts.
  void startProcess(int process);

  /// The current process ended after measuring [cells] cells.
  void endProcess(int cells);

  /// A state line from a child process, without [childLinePrefix].
  void childLine(String json);

  /// Redraws, if due.
  void tick();

  /// Removes the display.
  void clear();

  /// Draws the display again, now.
  void redraw();

  /// Writes [text] to the console, with the display out of its way.
  void console(String text);

  /// The run ended: removes the display and, with [summary] and except in
  /// a child, says how long the run took.
  Future<void> finish({bool summary = true});
}

/// Shows progress on [out] in [mode], and as a [RunObserver] learns what
/// is happening. Redraws at once when a benchmark changes phase, and a
/// cell, a process or the run ends; for warmup batches and samples at most
/// every 250 ms. A synchronous benchmark blocks every redraw while it
/// runs, so the display shows what it is about to do; drawn in another
/// isolate (see [ProgressMessages]), its clock keeps moving meanwhile.
final class ProgressReporter implements Progress {
  /// Creates a reporter.
  ///
  /// Parameters:
  /// - [mode]: how to show progress; [ProgressMode.off] shows nothing.
  /// - [out]: where to write, standard error in a real run.
  /// - [state]: the run's state.
  /// - [statistic]: how samples become the time per run shown.
  /// - [clock]: microseconds since some fixed moment.
  /// - [columns], [lines]: the terminal's size, for [ProgressMode.rich].
  /// - [size]: reads the terminal's size again before each redraw, so the
  ///   panel follows the terminal as it is resized; it returns `null` when
  ///   it cannot tell. Without it, the size stays [columns] by [lines].
  /// - [color]: whether [ProgressMode.rich] may use colors.
  /// - [console]: where [console] text goes, standard output in a real
  ///   run.
  /// - [wallClock]: the time of day, for when the run should end;
  ///   [DateTime.now] by default.
  ProgressReporter({
    required this.mode,
    required this.out,
    required this.state,
    required this.statistic,
    required int Function() clock,
    this.columns = 80,
    this.lines = 24,
    ({int columns, int lines})? Function()? size,
    this.color = true,
    StringSink? console,
    DateTime Function()? wallClock,
  })  : _clock = clock,
        _size = size,
        _console = console,
        _wallClock = wallClock ?? DateTime.now {
    _start = _processStart = _now;
    if (mode == ProgressMode.plain) _writeLine('microbench: ${state.label}');
  }

  /// How progress is shown.
  final ProgressMode mode;

  /// Where progress is written.
  final StringSink out;

  /// What is shown.
  final ProgressState state;

  /// How samples become the time per run shown.
  final Statistic statistic;

  /// The terminal's width and height, as last read.
  int columns, lines;

  /// Whether [ProgressMode.rich] uses colors.
  final bool color;

  final int Function() _clock;
  final ({int columns, int lines})? Function()? _size;
  final StringSink? _console;
  final DateTime Function() _wallClock;
  late final double _start;
  late double _processStart;
  double _lastDraw = double.negativeInfinity;

  /// Lines of the panel, or characters of the one-line display, on screen
  /// now.
  int _shown = 0;

  /// The characters in each line of the panel on screen now.
  var _lengths = const <int>[];

  /// Whether the one-line display is on screen, rather than the panel.
  bool _shownLine = false;

  int _printedCells = 0;

  double get _now => _clock().toDouble();

  @override
  bool get redraws => mode == ProgressMode.rich;

  @override
  bool get drawsElsewhere => false;

  // ---- What `microbench` tells it.

  @override
  void plannedCells(int cells) {
    state.totalCells = cells;
    _update(force: true);
  }

  @override
  void startProcess(int process) {
    state
      ..process = process
      ..cells = 0
      ..benches = const []
      ..title = null
      ..suite = null
      ..column = null
      ..rounds = 0;
    _printedCells = 0;
    _processStart = _now;
    state
      ..cellEnd = 0
      ..planEnd = null
      ..benchesDone = 0;
    _update(force: true);
  }

  @override
  void endProcess(int cells) {
    final took = _now - _processStart;
    // What the first process measured beats what was counted before it.
    if (state.processMicros.isEmpty) state.totalCells = cells;
    state.processMicros.add(took);
    if (mode == ProgressMode.plain && state.processes > 1) {
      _writeLine('${_prefix}process done: $cells cells in '
          '${formatElapsed(took)}');
    }
    _update(force: true);
  }

  @override
  void childLine(String json) {
    final before = state.cells;
    state.apply(jsonDecode(json) as Map<String, Object?>, _now - _processStart);
    _cellsEnded(state.cells - before);
    _update();
  }

  /// Redraws, if due: while children run, or in another isolate, the clock
  /// moves on its own.
  @override
  void tick() => _update();

  @override
  void console(String text) {
    clear();
    _console?.write(text);
    redraw();
  }

  @override
  Future<void> finish({bool summary = true}) async {
    if (mode == ProgressMode.child) {
      _emit();
      return;
    }
    clear();
    if (mode == ProgressMode.off || !summary) return;
    final cells = state.totalCells ?? state.cells;
    final processes =
        state.processes > 1 ? ' x ${state.processes} processes' : '';
    out.writeln('microbench: $cells cells$processes in '
        '${formatElapsed(_now - _start)}');
  }

  // ---- RunObserver.

  @override
  void cellsStarting(
    String? title,
    String suite,
    String column,
    List<String> names,
  ) {
    state
      ..title = title
      ..suite = suite
      ..column = column;
  }

  @override
  void measuring(List<String> names) {
    state
      ..benches = [for (final n in names) BenchProgress(n)]
      ..rounds = 0
      ..planEnd = null
      ..benchesDone = 0;
    _update(force: true);
  }

  @override
  void planned(double micros) {
    state.planEnd = _now - _processStart + micros;
    _update(force: true);
  }

  @override
  void opening(int index) {
    for (final b in state.benches) {
      if (b.phase == Phase.opening) b.phase = Phase.paused;
    }
    state.benches[index].phase = Phase.opening;
    _update(force: true);
  }

  @override
  void warming(int index, double perRunMicros, double bestMicros) {
    state.benches[index]
      ..phase = Phase.warming
      ..firstWarm ??= perRunMicros
      ..bestWarm = bestMicros;
    _update();
  }

  @override
  void warmed(int index, double micros) {
    state.benches[index]
      ..phase = Phase.paused
      ..warmMicros = micros;
    _update(force: true);
  }

  @override
  void round(int round, int rounds, int perRound, bool reversed) {
    state
      ..round = round
      ..rounds = rounds
      ..perRound = perRound
      ..reversed = reversed;
    for (final b in state.benches) {
      if (b.phase == Phase.measuring) b.phase = Phase.paused;
    }
    _update(force: true);
  }

  @override
  void sample(int index, double perRunMicros) {
    for (final b in state.benches) {
      if (b.phase == Phase.measuring) b.phase = Phase.paused;
    }
    state.benches[index]
      ..phase = Phase.measuring
      ..samples.add(perRunMicros);
    _update();
  }

  @override
  void finished(int index) {
    state.benches[index].phase = Phase.done;
    _update(force: true);
  }

  @override
  void cellDone(String row) {
    state
      ..cells += 1
      ..lastCell = [state.where, row].where((s) => s.isNotEmpty).join(' / ')
      ..benchesDone += 1;
    _cellsEnded(1);
    _update(force: true);
  }

  /// Notes when the last [count] cells ended, for [remainingMicros].
  void _cellsEnded(int count) {
    if (count <= 0) return;
    final at = _now - _processStart;
    state.cellEnd = at;
    if (state.processMicros.isEmpty) {
      for (var i = 0; i < count; i++) {
        state.firstCellEnds.add(at);
      }
    }
  }

  // ---- Showing it.

  void _update({bool force = false}) {
    if (mode == ProgressMode.off) return;
    if (mode == ProgressMode.plain) {
      _plainCells();
      return;
    }
    final now = _now;
    if (!force && now - _lastDraw < 250000) return;
    _lastDraw = now;
    if (mode == ProgressMode.child) {
      _emit();
    } else {
      redraw();
    }
  }

  void _emit() => out.write('$childLinePrefix'
      '${jsonEncode(state.toJson(statistic, _now - _processStart))}\n');

  void _writeLine(String line) => out.write('$line\n');

  String get _prefix =>
      state.processes > 1 ? '[${state.process}/${state.processes}] ' : '';

  /// A line for every cell finished since the last one.
  void _plainCells() {
    while (_printedCells < state.cells) {
      _printedCells++;
      final total = state.totalCells;
      final count = total == null ? '$_printedCells' : '$_printedCells/$total';
      final left = remainingMicros(state, _now - _processStart);
      final eta = left == null ? '' : ', ${formatRemaining(left)} left';
      _writeLine('$_prefix$count ${state.lastCell ?? ''}  '
          '${formatElapsed(_now - _start)} elapsed$eta');
    }
  }

  /// Removes what [redraw] drew. A terminal made narrower since wraps its
  /// longer lines onto more rows, so it moves up over those too.
  @override
  void clear() {
    if (_shown == 0) return;
    _resize();
    if (_shownLine) {
      final up = (_shown - 1) ~/ columns;
      out.write(up == 0 ? '\r${' ' * _shown}\r' : '\x1b[${up}A\r\x1b[J');
    } else {
      var rows = 0;
      for (final length in _lengths) {
        rows += length == 0 ? 1 : (length - 1) ~/ columns + 1;
      }
      out.write('\x1b[${rows}A\r\x1b[J');
    }
    _shown = 0;
  }

  /// Reads the terminal's size again, when it can.
  void _resize() {
    if (_size?.call() case final size?) {
      columns = size.columns;
      lines = size.lines;
    }
  }

  /// Draws the display again, now, to fit the terminal as it is.
  @override
  void redraw() {
    if (!redraws) return;
    _resize();
    final now = _now;
    final rich = richPanel(now);
    if (rich.length < lines) {
      clear();
      out.write('${rich.join('\n')}\n');
      _shown = rich.length;
      _lengths = [for (final line in rich) _visible(line)];
      _shownLine = false;
    } else {
      final text = _fit(progressLine(now));
      clear();
      out.write(text);
      _shown = text.length;
      _shownLine = true;
    }
  }

  String _fit(String line) => line.length < columns
      ? line
      : line.substring(0, math.max(0, columns - 1));

  String _paint(String code, String text) =>
      color ? '\x1b[${code}m$text\x1b[0m' : text;

  /// The elapsed time and the time left, such as
  /// `12:04 elapsed · about 21 min left`.
  String _times(double now, String dot) {
    final left = remainingMicros(state, now - _processStart);
    return '${formatElapsed(now - _start)} elapsed'
        '${left == null ? '' : '$dot${formatRemaining(left)} left'}';
  }

  /// The one-line display, in ASCII: `[2/3] cell 37/112 UTF-8 / decode ·
  /// dart:convert round 5/8 · about 21 min left`.
  String progressLine(double now) {
    final total = state.totalCells;
    final cell =
        total == null ? state.cells + 1 : math.min(state.cells + 1, total);
    BenchProgress? active;
    for (final b in state.benches) {
      if (b.phase != Phase.waiting && b.phase != Phase.done) active = b;
    }
    final doing = switch (active) {
      null => '',
      _ when state.rounds == 0 => ' - ${active.name} warming up',
      _ => ' - ${active.name} round ${state.round + 1}/${state.rounds}',
    };
    return '$_prefix'
        'cell ${total == null ? '$cell' : '$cell/$total'} ${state.where}'
        '$doing - ${_times(now, ' - ')}';
  }

  /// The panel's lines, cut to [columns].
  List<String> richPanel(double now) {
    final width = math.min(columns - 1, 72);
    final total = state.totalCells;
    final cell =
        total == null ? state.cells + 1 : math.min(state.cells + 1, total);
    final dot = _grey(' · ');
    final rule = _grey(' ${'─' * math.max(0, width - 2)}');
    final rows = <String>[
      rule,
      ' ${_paint('1;36', 'microbench')}$dot'
          '${state.label.split(' · ').join(dot)}',
      rule,
    ];
    final process = state.processes > 1
        ? '${_grey('process')} ${_paint('1', '${state.process}')}'
            '${_grey('/${state.processes}')}  '
        : '';
    if (total == null) {
      rows.add(' $process${_grey('cell')} ${_paint('1', '$cell')}');
    } else {
      final done =
          (state.processMicros.length.clamp(0, state.processes) * total +
                  state.cells) /
              (state.processes * math.max(total, 1));
      rows.add(' $process${_bar(done, 20, '36')}  ${_grey('cell')} '
          '${_paint('1', '$cell')}${_grey(' of $total')}');
    }
    final left = remainingMicros(state, now - _processStart);
    rows.add(' ${_paint('1', formatElapsed(now - _start))} ${_grey('elapsed')}'
        '${left == null ? '' : '$dot${_paint('1;33', formatRemaining(left))}'
            ' ${_grey('left')}$dot${_grey('done at')} '
            '${_paint('1', _timeOfDay(left))}'}');
    if (state.benches.isNotEmpty) {
      final round = state.rounds == 0
          ? _paint('33', 'warming up')
          : '${_grey('round')} ${state.round + 1}${_grey('/${state.rounds}')}'
              '  ${_paint('35', '▶ ${state.reversed ? 'B A' : 'A B'}')}';
      final where = _paint('1', state.where);
      final pad = math.max(1, width - 1 - _visible(where) - _visible(round));
      rows
        ..add('')
        ..add(' $where${' ' * pad}$round');
      final nameWidth = math.min(
          24, state.benches.map((b) => b.name.length).reduce(math.max));
      // As many benchmarks as fit, so the panel stays shorter than the
      // terminal: a line summing up the others takes one too.
      final room = lines - 1 - rows.length;
      final count = state.benches.length;
      final shown = count <= room ? count : math.max(1, room - 1);
      final times = [for (final b in state.benches) b.estimate(statistic)];
      final best = _fastest(times);
      for (var i = 0; i < shown; i++) {
        rows.add(_benchLine(state.benches[i], nameWidth, times[i], best));
      }
      if (count > shown) rows.add(_hidden(state.benches.sublist(shown)));
    }
    return [
      for (final line in rows) _cut(line, columns - 1).trimRight(),
    ];
  }

  String _grey(String text) => _paint('90', text);

  /// The states a benchmark of the panel can be in, as [_hidden] counts
  /// them: the words of its line, and their color, if any.
  static const _states = [
    ('waiting', '90'),
    ('setting up', null),
    ('warming up', '33'),
    ('warmed up', '90'),
    ('measuring', '36'),
    ('done', '32'),
  ];

  /// The index in [_states] of the state of [b].
  int _stateOf(BenchProgress b) => switch (b.phase) {
        Phase.waiting => 0,
        Phase.opening => 1,
        Phase.warming => 2,
        // Paused part-way through its samples, it shows them.
        Phase.paused when b.taken > 0 && state.rounds > 0 => 4,
        Phase.paused => b.warmMicros > 0 ? 3 : 0,
        Phase.measuring => 4,
        Phase.done => 5,
      };

  /// The benchmarks the panel has no room for, in one line: how many are
  /// in each state, as `+3 more: 1 warming up · 2 warmed up`.
  String _hidden(List<BenchProgress> hidden) {
    final counts = List.filled(_states.length, 0);
    for (final b in hidden) {
      counts[_stateOf(b)]++;
    }
    final parts = [
      for (final (i, (words, code)) in _states.indexed)
        if (counts[i] > 0)
          code == null
              ? '${counts[i]} $words'
              : _paint(code, '${counts[i]} $words'),
    ];
    return '   ${_grey('+${hidden.length} more:')} '
        '${parts.join(_grey(' · '))}';
  }

  /// A bar of [width] cells, [fraction] of them filled in color [code].
  String _bar(double fraction, int width, String code) {
    final filled = (fraction.clamp(0.0, 1.0) * width).round();
    return '${_paint(code, '█' * filled)}${_grey('░' * (width - filled))}';
  }

  /// A duration with its number bold and its unit grey: `2.4 µs/run`.
  String _perRun(double micros) {
    final text = formatDuration(micros);
    final space = text.lastIndexOf(' ');
    final unit = '${text.substring(space)}/run';
    return '${_paint('1', text.substring(0, space))}'
        '${_grey(unit)}${' ' * math.max(0, 11 - text.length - 4)}';
  }

  /// The line of [b], whose time per run so far is [time], in a cell whose
  /// fastest so far is [best] (see [_fastest]).
  String _benchLine(
      BenchProgress b, int nameWidth, double? time, double? best) {
    final name = b.name.length > nameWidth
        ? '${b.name.substring(0, nameWidth - 1)}…'
        : b.name.padRight(nameWidth);
    final of = state.rounds * state.perRound;
    final sampled = b.taken > 0 && state.rounds > 0;
    final (glyph, code) = switch (b.phase) {
      Phase.waiting => ('·', '90'),
      Phase.opening => ('○', '90'),
      Phase.warming => ('◐', '33'),
      Phase.paused => ('○', '0'),
      Phase.measuring => ('●', '1;36'),
      Phase.done => ('✓', '32'),
    };
    final String text;
    var extras = const <String>[];
    if (b.phase == Phase.waiting) {
      text = _grey('waiting');
    } else if (b.phase == Phase.opening) {
      text = 'setting up';
    } else if (b.phase == Phase.warming) {
      text = '${_paint('33', 'warming up')} '
          '${_grey('${formatDuration(b.firstWarm!)} →')} '
          '${formatDuration(b.bestWarm!)}';
    } else if (sampled) {
      final barCode = switch (b.phase) {
        Phase.done => '32',
        Phase.measuring => '36',
        _ => '37',
      };
      text = '${_bar(b.taken / math.max(of, 1), 10, barCode)}  '
          '${_grey('${b.taken}/$of'.padLeft(7))}'
          '${time == null ? '' : '  ${_perRun(time)}'}';
      extras = [
        if (b.spread() case final spread?) _spread(spread),
        if (_rank(time, best) case final rank?) rank,
      ];
    } else if (b.phase == Phase.paused) {
      text = b.warmMicros > 0
          ? _grey('warmed up ${formatElapsedShort(b.warmMicros)}')
          : _grey('waiting');
    } else {
      text = _paint('36', b.phase == Phase.done ? 'done' : 'measuring');
    }
    // Paused part-way through its samples, it is on its way: cyan.
    final mark = b.phase == Phase.paused
        ? _paint(sampled ? '36' : '90', glyph)
        : _paint(code, glyph);
    final label = switch (b.phase) {
      Phase.waiting => _grey(name),
      Phase.measuring || Phase.warming || Phase.done => _paint(code, name),
      _ => name,
    };
    var line = '   $mark $label  $text';
    // What does not fit is left out, the rank first.
    for (final extra in extras) {
      final longer = '$line  $extra';
      if (_visible(longer) >= columns) break;
      line = longer;
    }
    return line;
  }

  /// The lowest of [times] once two or more are known, else `null`.
  static double? _fastest(List<double?> times) {
    double? best;
    var known = 0;
    for (final time in times) {
      if (time == null) continue;
      known++;
      if (best == null || time < best) best = time;
    }
    return known >= 2 ? best : null;
  }

  /// How a benchmark of [time] per run compares with the [best] of its
  /// cell so far, as the tables compare with the best of a column: a green
  /// star on the best, else how many times slower in red, such as `↓1.43×`,
  /// even `↓1×` when the two are equal to two decimals. `null` without a
  /// [time] or a [best], and when there is no finite ratio (a best of 0).
  String? _rank(double? time, double? best) {
    if (time == null || best == null) return null;
    if (time <= best) return _paint('1;32', '★');
    if (best <= 0) return null;
    return _paint('31', '↓${formatDecimal(time / best)}×');
  }

  /// [spread] as `±0.4%`, yellow above 2%, padded so ratios line up.
  String _spread(double spread) {
    final text = '±${formatDecimal(spread * 100, 1)}%';
    return '${_paint(spread > 0.02 ? '33' : '90', text)}'
        '${' ' * math.max(0, 5 - text.length)}';
  }

  /// The time of day [micros] from now, such as `23:41`.
  String _timeOfDay(double micros) {
    final at = _wallClock().add(Duration(microseconds: micros.round()));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}';
  }

  /// The length of [text] on screen, without its color escapes.
  static int _visible(String text) =>
      text.replaceAll(RegExp('\x1b\\[[0-9;]*m'), '').runes.length;

  /// [line] cut to [width] characters, ignoring color escapes.
  static String _cut(String line, int width) {
    final plain = line.replaceAll(RegExp('\x1b\\[[0-9;]*m'), '');
    if (plain.length <= width) return line;
    // Cut the plain text; colors are dropped from a line that does not fit.
    return plain.substring(0, math.max(0, width));
  }
}

/// [micros] as seconds with two decimals: `0.31 s`.
String formatElapsedShort(double micros) => '${formatDecimal(micros / 1e6)} s';

/// A [Progress] that sends what it is told to a [ProgressReporter] in
/// another isolate, which [applyProgressMessage] hands it to. A synchronous
/// benchmark holds this isolate for as long as one call takes; the other
/// keeps drawing, so its clock keeps moving.
final class ProgressMessages implements Progress {
  /// Creates a [Progress] that passes every message to `send`, and asks
  /// `finish` to end the display.
  ProgressMessages(this._send, this._finish);

  final void Function(List<Object?> message) _send;
  final Future<void> Function(bool summary) _finish;

  @override
  bool get redraws => true;

  @override
  bool get drawsElsewhere => true;

  @override
  void plannedCells(int cells) => _send(['plannedCells', cells]);

  @override
  void startProcess(int process) => _send(['startProcess', process]);

  @override
  void endProcess(int cells) => _send(['endProcess', cells]);

  @override
  void childLine(String json) => _send(['childLine', json]);

  /// Nothing: the other isolate keeps its own time.
  @override
  void tick() {}

  @override
  void clear() => _send(const ['clear']);

  @override
  void redraw() => _send(const ['redraw']);

  @override
  void console(String text) => _send(['console', text]);

  @override
  Future<void> finish({bool summary = true}) => _finish(summary);

  @override
  void cellsStarting(
    String? title,
    String suite,
    String column,
    List<String> names,
  ) =>
      _send(['cellsStarting', title, suite, column, names]);

  @override
  void measuring(List<String> names) => _send(['measuring', names]);

  @override
  void opening(int index) => _send(['opening', index]);

  @override
  void warming(int index, double perRunMicros, double bestMicros) =>
      _send(['warming', index, perRunMicros, bestMicros]);

  @override
  void warmed(int index, double micros) => _send(['warmed', index, micros]);

  @override
  void planned(double micros) => _send(['planned', micros]);

  @override
  void round(int round, int rounds, int perRound, bool reversed) =>
      _send(['round', round, rounds, perRound, reversed]);

  @override
  void sample(int index, double perRunMicros) =>
      _send(['sample', index, perRunMicros]);

  @override
  void finished(int index) => _send(['finished', index]);

  @override
  void cellDone(String row) => _send(['cellDone', row]);
}

/// Tells [reporter] what a [ProgressMessages] [message] says.
///
/// Throws:
/// - [ArgumentError] if [message] is not one [ProgressMessages] sends.
void applyProgressMessage(ProgressReporter reporter, List<Object?> message) {
  switch (message) {
    case ['plannedCells', final int cells]:
      reporter.plannedCells(cells);
    case ['startProcess', final int process]:
      reporter.startProcess(process);
    case ['endProcess', final int cells]:
      reporter.endProcess(cells);
    case ['childLine', final String json]:
      reporter.childLine(json);
    case ['clear']:
      reporter.clear();
    case ['redraw']:
      reporter.redraw();
    case ['console', final String text]:
      reporter.console(text);
    case [
        'cellsStarting',
        final String? title,
        final String suite,
        final String column,
        final List<Object?> names
      ]:
      reporter.cellsStarting(title, suite, column, names.cast<String>());
    case ['measuring', final List<Object?> names]:
      reporter.measuring(names.cast<String>());
    case ['opening', final int index]:
      reporter.opening(index);
    case ['warming', final int index, final double perRun, final double best]:
      reporter.warming(index, perRun, best);
    case ['warmed', final int index, final double micros]:
      reporter.warmed(index, micros);
    case ['planned', final double micros]:
      reporter.planned(micros);
    case [
        'round',
        final int round,
        final int rounds,
        final int perRound,
        final bool reversed
      ]:
      reporter.round(round, rounds, perRound, reversed);
    case ['sample', final int index, final double perRun]:
      reporter.sample(index, perRun);
    case ['finished', final int index]:
      reporter.finished(index);
    case ['cellDone', final String row]:
      reporter.cellDone(row);
    default:
      throw ArgumentError.value(message, 'message', 'not a progress message');
  }
}
