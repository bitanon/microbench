// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart' show Statistic;
import 'package:microbench/src/progress.dart';
import 'package:test/test.dart';

import '../utils.dart';

/// A reporter on [out] whose clock moves 0.3 s per reading, so every
/// update is due.
ProgressReporter reporter(
  ProgressMode mode,
  StringBuffer out, {
  int processes = 1,
  int columns = 100,
  int lines = 40,
  bool color = false,
}) {
  var now = 0;
  return ProgressReporter(
    mode: mode,
    out: out,
    state: ProgressState('full · $processes processes', processes),
    statistic: Statistic.median,
    clock: () => now += 300000,
    columns: columns,
    lines: lines,
    color: color,
  );
}

/// Measures one cell of two benchmarks, `a` and `b`, through [r].
void measureCell(ProgressReporter r) {
  r
    ..cellsStarting('T', 'g', 'c', ['a', 'b'])
    ..measuring(['a', 'b'])
    ..opening(0)
    ..opening(1)
    ..warming(0, 3, 3)
    ..warming(0, 2.5, 2.5)
    ..warmed(0, 310000)
    ..warming(1, 4, 4)
    ..warmed(1, 200000)
    ..round(0, 2, 2, false)
    ..sample(0, 2)
    ..sample(0, 3)
    ..sample(1, 4)
    ..round(1, 2, 2, true)
    ..sample(1, 4)
    ..finished(1)
    ..sample(0, 2)
    ..finished(0)
    ..cellDone('a')
    ..cellDone('b');
}

void main() {
  group('selectProgressMode', () {
    test('picks the mode from the flag and the terminal', () {
      ProgressMode mode(String flag,
              {bool web = false,
              bool terminal = true,
              bool ansi = true,
              String? term = 'xterm',
              bool ci = false}) =>
          selectProgressMode(flag,
              web: web, terminal: terminal, ansi: ansi, term: term, ci: ci);

      expect(mode('auto'), ProgressMode.rich);
      expect(mode('auto', term: null), ProgressMode.rich);
      expect(mode('auto', ansi: false), ProgressMode.plain);
      expect(mode('auto', term: 'dumb'), ProgressMode.plain);
      expect(mode('auto', terminal: false), ProgressMode.plain);
      expect(mode('auto', ci: true), ProgressMode.plain);
      expect(mode('auto', web: true), ProgressMode.off);
      // Asked for by name, whatever the terminal.
      expect(mode('rich', terminal: false), ProgressMode.rich);
      expect(mode('plain', web: true), ProgressMode.plain);
      expect(mode('plain'), ProgressMode.plain);
      expect(mode('off'), ProgressMode.off);
      expect(
          () => mode('loud'),
          throwsWith<FormatException>(
              'FormatException: invalid --progress\nloud'));
      expect(progressModes, ['auto', 'rich', 'plain', 'off']);
      expect(
          () => mode('line'),
          throwsWith<FormatException>(
              'FormatException: invalid --progress\nline'));
    });
  });

  group('time formats', () {
    test('elapsed, remaining and short elapsed time', () {
      expect(formatElapsed(0), '0:00');
      expect(formatElapsed(65.9e6), '1:05');
      expect(formatElapsed(3725e6), '1:02:05');
      expect(formatRemaining(0), 'about 1 s');
      expect(formatRemaining(45e6), 'about 45 s');
      expect(formatRemaining(21 * 60e6), 'about 21 min');
      expect(formatElapsedShort(310000), '0.31 s');
    });
  });

  group('remainingMicros', () {
    test('is unknown without the number of cells', () {
      expect(remainingMicros(ProgressState('', 3)..cells = 5, 1e6), isNull);
    });

    test('in the first process, unknown until its first cell is done', () {
      final state = ProgressState('', 3)..totalCells = 10;
      expect(remainingMicros(state, 5e6), isNull);
    });

    test('in the first process, from the plan once warmed up', () {
      // 10 cells, measured 2 at a time; the first 2 planned to end at 20 s.
      final state = ProgressState('', 2)
        ..totalCells = 10
        ..benches = [BenchProgress('a'), BenchProgress('b')]
        ..planEnd = 20e6;
      // 15 s in: 5 s left of these, then 8 cells at 10 s each, then one
      // process as long as this one.
      expect(remainingMicros(state, 15e6), 85e6 + (15e6 + 85e6));
      // Past the plan: only the cells after these.
      expect(remainingMicros(state, 25e6), 80e6 + (25e6 + 80e6));
      // With cells done, the cells after these go at their pace.
      state
        ..cells = 2
        ..cellEnd = 30e6
        ..planEnd = 40e6;
      expect(remainingMicros(state, 35e6), (5e6 + 6 * 15e6) * 2 + 35e6);
      // Measured together, done one after another: the first done says
      // nothing of the second, measured already.
      state
        ..cells = 3
        ..benchesDone = 1
        ..cellEnd = 40e6;
      expect(remainingMicros(state, 40e6), 6 * (40e6 / 3) * 2 + 40e6);
    });

    test('in the first process, the cells left at its pace so far', () {
      // 10 cells; 4 done in 40 s, the last at 40 s.
      final state = ProgressState('', 3)
        ..totalCells = 10
        ..cells = 4
        ..cellEnd = 40e6;
      // 6 cells at 10 s, then 2 processes of 100 s.
      expect(remainingMicros(state, 40e6), 60e6 + 200e6);
      // 5 s into the fifth cell: it counts down, the whole run stays.
      expect(remainingMicros(state, 45e6), 55e6 + 200e6);
      // Overrun, it still counts the cells after this one.
      expect(remainingMicros(state, 70e6), 50e6 + 2 * 120e6);
      // One process: nothing after it.
      final one = ProgressState('', 1)
        ..totalCells = 2
        ..cells = 1
        ..cellEnd = 3e6;
      expect(remainingMicros(one, 3e6), 3e6);
      // Every cell done: only the later processes.
      state
        ..cells = 10
        ..cellEnd = 100e6;
      expect(remainingMicros(state, 100e6), 200e6);
    });

    test('the cells left at this pace, then the processes left', () {
      final state = ProgressState('', 3)
        ..totalCells = 10
        ..processMicros.addAll([100e6, 80e6])
        ..process = 2
        ..cells = 4;
      // 6 cells at 10 s each, then one process of 90 s.
      expect(remainingMicros(state, 40e6), 60e6 + 90e6);
      // Before the first cell, at the pace of the finished processes.
      state.cells = 0;
      expect(remainingMicros(state, 0), 90e6 + 90e6);
      // More cells than the first process had: none left here.
      state
        ..process = 3
        ..cells = 12;
      expect(remainingMicros(state, 1e6), 0);
    });

    test('counts down through a slow cell, by the first process', () {
      // 4 cells; the third took 70 of the first process's 100 s.
      final state = ProgressState('', 3)
        ..totalCells = 4
        ..processMicros.add(100e6)
        ..firstCellEnds.addAll([10e6, 20e6, 90e6, 100e6])
        ..process = 2
        ..cells = 2
        ..cellEnd = 20e6;
      // In the slow cell: it goes down as time passes, where the pace of
      // the cells so far had it go up (from 130 s to 160 s).
      expect(remainingMicros(state, 30e6), 70e6 + 100e6);
      expect(remainingMicros(state, 60e6), 40e6 + 100e6);
      // Overrun, it still counts the last cell.
      expect(remainingMicros(state, 95e6), 10e6 + 100e6);
      // Twice as slow as the first process so far: twice as long.
      state.cellEnd = 40e6;
      expect(remainingMicros(state, 50e6), 150e6 + 100e6);
      // Before its first cell, at the pace of the finished processes.
      state
        ..cells = 0
        ..cellEnd = 0;
      expect(remainingMicros(state, 5e6), 95e6 + 100e6);
      // Every cell done: what the scaled process has left.
      state
        ..process = 3
        ..cells = 4
        ..cellEnd = 100e6;
      expect(remainingMicros(state, 99e6), 1e6);
      expect(remainingMicros(state, 101e6), 0);
    });

    test('the first process tells when each cell ended', () {
      final r = reporter(ProgressMode.off, StringBuffer(), processes: 2)
        ..startProcess(1)
        ..cellDone('a')
        ..cellDone('b');
      final ends = r.state.firstCellEnds;
      expect(ends, hasLength(2));
      expect(ends[1], greaterThan(ends[0]));
      expect(r.state.cellEnd, ends[1]);
      r
        ..endProcess(2)
        ..startProcess(2);
      expect(r.state.cellEnd, 0);
      const cell = '{"b":[],"r":0,"R":0,"q":0,"v":false,"n":1}';
      r.childLine(cell);
      final end = r.state.cellEnd;
      expect(end, greaterThan(0));
      // No new cell, nothing noted; a later process adds no profile.
      r.childLine(cell);
      expect(r.state.cellEnd, end);
      expect(ends, hasLength(2));
    });

    test('a plan holds until the next measuring, and reaches the parent', () {
      var now = 0;
      final r = ProgressReporter(
        mode: ProgressMode.child,
        out: StringBuffer(),
        state: ProgressState('', 1),
        statistic: Statistic.median,
        clock: () => now,
      )..startProcess(1);
      r.measuring(['a']);
      now = 4000000;
      r.planned(6e6);
      expect(r.state.planEnd, 10e6);
      // Read by the parent 3 s into its own process: 6 s from then.
      final json = jsonEncode(r.state.toJson(Statistic.median, 4e6));
      final parent = ProgressState('', 1)
        ..apply(jsonDecode(json) as Map<String, Object?>, 3e6);
      expect(parent.planEnd, 9e6);
      r.cellDone('a');
      expect(r.state.planEnd, 10e6);
      expect(r.state.pending, 0);
      final done = jsonEncode(r.state.toJson(Statistic.median, 4e6));
      parent.apply(jsonDecode(done) as Map<String, Object?>, 3e6);
      expect(parent.benchesDone, 1);
      r.measuring(['b', 'c']);
      expect(r.state.planEnd, isNull);
      expect(r.state.pending, 2);
    });

    test(
        'a count before the first process gives the total, which the '
        'first process corrects', () {
      final r = reporter(ProgressMode.off, StringBuffer(), processes: 3)
        ..plannedCells(5);
      expect(r.state.totalCells, 5);
      r
        ..startProcess(1)
        ..endProcess(4);
      expect(r.state.totalCells, 4);
      // A later process does not change it.
      r
        ..startProcess(2)
        ..endProcess(3);
      expect(r.state.totalCells, 4);
    });
  });

  group('JSON state', () {
    test('BenchProgress and ProgressState round-trip through JSON', () {
      final r = reporter(ProgressMode.off, StringBuffer());
      measureCell(r);
      final json = jsonDecode(jsonEncode(r.state.toJson(Statistic.median)))
          as Map<String, Object?>;
      final copy = ProgressState('', 1)..apply(json);
      expect(copy.where, 'T / g / c');
      expect(copy.round, 1);
      expect(copy.rounds, 2);
      expect(copy.perRound, 2);
      expect(copy.reversed, isTrue);
      expect(copy.cells, 2);
      expect(copy.lastCell, 'T / g / c / b');
      final a = copy.benches.first;
      expect(a.name, 'a');
      expect(a.phase, Phase.done);
      expect(a.firstWarm, 3);
      expect(a.bestWarm, 2.5);
      expect(a.warmMicros, 310000);
      expect(a.taken, 3);
      expect(a.estimate(Statistic.median), 2);
      // Nothing measured yet: no estimate.
      final fresh = BenchProgress('x');
      expect(fresh.estimate(Statistic.median), isNull);
      expect(fresh.toJson(Statistic.median).containsKey('e'), isFalse);
    });
  });

  group('off mode', () {
    test('off writes nothing', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.off, out)..startProcess(1);
      measureCell(r);
      r
        ..endProcess(2)
        ..tick()
        ..redraw()
        ..finish();
      expect(out.toString(), isEmpty);
    });
  });

  group('plain mode', () {
    test('plain: a line per cell and per process, in ASCII', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.plain, out, processes: 2)
        ..startProcess(1);
      measureCell(r);
      r
        ..endProcess(2)
        ..startProcess(2)
        ..childLine('{"b":[],"r":0,"R":0,"q":0,"v":false,"n":1,'
            '"d":"T / g / c / a"}');
      r.finish();
      final lines = out.toString().split('\n');
      expect(lines[0], 'microbench: full · 2 processes');
      expect(lines[1], startsWith('[1/2] 1 T / g / c / a  '));
      expect(lines[1], endsWith(' elapsed'));
      expect(lines[2], startsWith('[1/2] 2 T / g / c / b  '));
      expect(lines[3], startsWith('[1/2] process done: 2 cells in '));
      // Now the total and the time left are known.
      expect(lines[4], startsWith('[2/2] 1/2 T / g / c / a  '));
      expect(lines[4], endsWith(' left'));
      expect(lines[5], startsWith('microbench: 2 cells x 2 processes in '));
      expect(lines[6], isEmpty);
      for (final line in lines.skip(1)) {
        expect(line.codeUnits.every((c) => c >= 0x20 && c < 0x7F), isTrue,
            reason: line);
      }
    });

    test('plain: with the cells counted, the time left from the first cell',
        () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.plain, out, processes: 2)
        ..plannedCells(2)
        ..startProcess(1);
      measureCell(r);
      final lines = out.toString().split('\n');
      expect(lines[1], startsWith('[1/2] 1/2 T / g / c / a  '));
      expect(lines[1], endsWith(' left'));
    });

    test('plain with one process has no prefix', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.plain, out)..startProcess(1);
      measureCell(r);
      r
        ..endProcess(2)
        ..finish();
      expect(out.toString(), contains('\n1 T / g / c / a  '));
      expect(out.toString(), isNot(contains('process done')));
      expect(out.toString(), contains('\nmicrobench: 2 cells in '));
    });
  });

  group('rich mode', () {
    test('shows what every benchmark is doing', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out, processes: 3)..startProcess(1);
      final panels = <String>[];
      void snap() => panels.add(r.richPanel(0).join('\n'));
      r
        ..cellsStarting('UTF-8', 'decode', '1 KB', ['lib', 'dart:convert'])
        ..measuring(['lib', 'dart:convert']);
      snap();
      r.opening(0);
      snap();
      r.warming(0, 2.48, 2.41);
      snap();
      r
        ..warmed(0, 310000)
        ..round(4, 8, 15, true)
        ..sample(1, 2.4);
      snap();
      r.finished(0);
      snap();

      expect(panels[0], contains(' microbench · full · 3 processes\n'));
      expect(panels[0], contains(' process 1/3  cell 1\n'));
      expect(panels[0], contains('UTF-8 / decode / 1 KB'));
      expect(panels[0], contains('warming up'));
      expect(panels[0], contains('· lib           waiting'));
      expect(panels[1], contains('○ lib           setting up'));
      expect(
          panels[2], contains('◐ lib           warming up 2.48 µs → 2.41 µs'));
      expect(panels[3], contains('round 5/8  ▶ B A'));
      expect(panels[3], contains('○ lib           warmed up 0.31 s'));
      expect(panels[3],
          contains('● dart:convert  ░░░░░░░░░░    1/120  2.4 µs/run'));
      expect(panels[4], contains('✓ lib           done'));
    });

    test('a bar and the time left once the total is known', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out, processes: 2)..startProcess(1);
      measureCell(r);
      r
        ..endProcess(2)
        ..startProcess(2)
        ..cellDone('a');
      final panel = r.richPanel(0);
      // 3 of 4 cells.
      expect(panel[3], ' process 2/2  ███████████████░░░░░  cell 2 of 2');
      expect(panel[4], contains('left'));
    });

    /// A rich reporter in process 2 of 2, where process 1 took 10 minutes
    /// for one cell, now measuring [samples] of four benchmarks a to d.
    ProgressReporter measured(int columns) {
      var now = 0;
      final r = ProgressReporter(
        mode: ProgressMode.rich,
        out: StringBuffer(),
        state: ProgressState('full', 2),
        statistic: Statistic.median,
        clock: () => now,
        columns: columns,
        wallClock: () => DateTime(2026, 12, 6, 23, 50),
      )..startProcess(1);
      now = 600000000;
      r
        ..endProcess(1)
        ..startProcess(2)
        ..cellsStarting('T', 'g', 'c', ['a', 'b', 'c', 'd'])
        ..measuring(['a', 'b', 'c', 'd'])
        ..round(0, 1, 8, false);
      for (var i = 0; i < 8; i++) {
        r
          ..sample(0, 2)
          ..sample(1, 1)
          ..sample(2, i.isEven ? 3.9 : 4.1)
          ..sample(3, 1.001);
      }
      return r;
    }

    String plain(String line) => line.replaceAll(RegExp('\x1b\\[[0-9;]*m'), '');

    test('the spread, a star on the fastest, and when the run ends', () {
      final panel = measured(80).richPanel(600000000);
      final text = panel.map(plain).toList();
      expect(text[4], ' 10:00 elapsed · about 10 min left · done at 00:00');
      // As in the tables: the others show how many times slower they are
      // than the fastest so far, b.
      expect(text,
          contains('   ○ a  ██████████      8/8  2 µs/run     ±0%    ↓2×'));
      expect(
          text, contains('   ○ b  ██████████      8/8  1 µs/run     ±0%    ★'));
      expect(text,
          contains('   ○ c  ██████████      8/8  4 µs/run     ±2.4%  ↓4×'));
      // Equal to two decimals: the slowdown still shows, as 1×.
      expect(text,
          contains('   ● d  ██████████      8/8  1 µs/run     ±0%    ↓1×'));
      final colored = panel.join('\n');
      // Yellow when the samples vary by more than 2%; the star green and
      // the slowdowns red.
      expect(colored, contains('\x1b[33m±2.4%\x1b[0m'));
      expect(colored, contains('\x1b[90m±0%\x1b[0m'));
      expect(colored, contains('\x1b[1;32m★\x1b[0m'));
      expect(colored, contains('\x1b[31m↓4×\x1b[0m'));
      expect(colored, isNot(contains('faster')));
      expect(colored, isNot(contains('slower')));
    });

    test('on a narrow terminal, the slowdown goes first, then the spread', () {
      final c = [
        for (final columns in [80, 51, 44])
          measured(columns).richPanel(0).map(plain).firstWhere(
                (l) => l.startsWith('   ○ c'),
              ),
      ];
      expect(c[0], endsWith('±2.4%  ↓4×'));
      expect(c[1], endsWith('4 µs/run     ±2.4%'));
      expect(c[2], endsWith('4 µs/run'));
    });

    test('the star waits for two times, and a time of 0 is the fastest', () {
      List<String> panel(List<double?> times) {
        final r = ProgressReporter(
          mode: ProgressMode.rich,
          out: StringBuffer(),
          state: ProgressState('full', 1),
          statistic: Statistic.median,
          clock: () => 0,
          columns: 80,
        )
          ..startProcess(1)
          ..cellsStarting('T', 'g', 'c', ['a', 'b'])
          ..measuring(['a', 'b'])
          ..round(0, 1, 1, false);
        for (var i = 0; i < times.length; i++) {
          if (times[i] case final time?) r.sample(i, time);
        }
        return [
          for (final line in r.richPanel(0).map(plain))
            if (line.startsWith('   ○ ') || line.startsWith('   ● ')) line,
        ];
      }

      // One time alone: nothing to compare with.
      expect(panel([2, null]).first, endsWith('2 µs/run'));
      // A time of 0 is the fastest; there is no finite ratio to it.
      final zero = panel([0, 2]);
      expect(zero.first, endsWith('★'));
      expect(zero.last, endsWith('2 µs/run'));
    });

    test('the spread needs four samples, and a child sends it', () {
      final b = BenchProgress('x');
      expect(b.spread(), isNull);
      b.samples.addAll([1, 1, 1]);
      expect(b.spread(), isNull);
      b.samples.addAll([1.1, 1.2, 1.3, 1.4, 1.5]);
      // Quartiles 1 and 1.3 about a median of 1.2.
      expect(b.spread(), closeTo(0.125, 1e-9));
      final json = b.toJson(Statistic.median);
      expect(json['s'], b.spread());
      expect(BenchProgress.fromJson(json).spread(), b.spread());
      expect(
          BenchProgress.fromJson(BenchProgress('y').toJson(Statistic.median))
              .spread(),
          isNull);
    });

    test('colors, and long lines cut to the width', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out, color: true, columns: 40)
        ..startProcess(1)
        ..measuring(['a' * 40]);
      final panel = r.richPanel(0);
      expect(panel[1], contains('\x1b[1;36mmicrobench\x1b[0m'));
      for (final line in panel) {
        expect(
            line.replaceAll(RegExp('\x1b\\[[0-9;]*m'), '').length, lessThan(40),
            reason: line);
      }
      // The name is cut to 24 characters.
      expect(panel.last, contains('${'a' * 23}…'));
    });

    test('as many benchmarks as the terminal has room for', () {
      final r = reporter(ProgressMode.rich, StringBuffer())
        ..measuring([for (var i = 0; i < 30; i++) 'b$i']);
      final panel = r.richPanel(0);
      expect(panel.where((l) => l.contains('waiting')), hasLength(30));
      expect(panel.last, isNot(contains('more')));
    });

    test('fewer benchmarks on a short terminal, so the panel still fits', () {
      List<String> panel(int lines, int benches) =>
          (reporter(ProgressMode.rich, StringBuffer(), lines: lines)
                ..measuring([for (var i = 0; i < benches; i++) 'b$i']))
              .richPanel(0);
      // 7 lines before the benchmarks: all 8 fit in 16 lines, but of 10,
      // 7 do, and the line summing up the others takes the 8th.
      expect(panel(16, 8), hasLength(15));
      expect(panel(16, 10), hasLength(15));
      expect(panel(16, 10).last, '   +3 more: 3 waiting');
      // Always one benchmark, even when the panel then does not fit.
      expect(panel(9, 10).where((l) => l.startsWith('   · ')), hasLength(1));
      expect(panel(9, 10).last, '   +9 more: 9 waiting');
      final out = StringBuffer();
      reporter(ProgressMode.rich, out, lines: 16)
          .measuring([for (var i = 0; i < 10; i++) 'b$i']);
      expect(out.toString(), contains('+3 more: 3 waiting\n'));
      final short = StringBuffer();
      reporter(ProgressMode.rich, short, lines: 9)
          .measuring([for (var i = 0; i < 10; i++) 'b$i']);
      expect(short.toString(), isNot(contains('\n')));
    });

    test('the hidden benchmarks: how many are in each state', () {
      // 7 benchmarks fit in 16 lines; b7 to b11 do not.
      final r = reporter(ProgressMode.rich, StringBuffer(), lines: 16)
        ..measuring([for (var i = 0; i < 12; i++) 'b$i'])
        ..warming(8, 3, 3)
        ..warmed(9, 1000)
        ..opening(7);
      expect(r.richPanel(0).last,
          '   +5 more: 2 waiting · 1 setting up · 1 warming up · 1 warmed up');
      r
        ..round(0, 2, 2, false)
        ..sample(10, 2)
        ..sample(11, 2)
        ..finished(8);
      // b10 paused part-way through its samples counts as measuring.
      expect(r.richPanel(0).last,
          '   +5 more: 1 setting up · 1 warmed up · 2 measuring · 1 done');
      final colored =
          reporter(ProgressMode.rich, StringBuffer(), lines: 16, color: true)
            ..measuring([for (var i = 0; i < 9; i++) 'b$i'])
            ..warming(8, 3, 3);
      expect(
          colored.richPanel(0).last,
          '   \x1b[90m+2 more:\x1b[0m \x1b[90m1 waiting\x1b[0m'
          '\x1b[90m · \x1b[0m\x1b[33m1 warming up\x1b[0m');
    });

    test('follows the terminal as it is resized', () {
      var size = (columns: 100, lines: 40);
      final out = StringBuffer();
      var now = 0;
      final r = ProgressReporter(
        mode: ProgressMode.rich,
        out: out,
        state: ProgressState('full', 1),
        statistic: Statistic.median,
        clock: () => now += 300000,
        columns: 100,
        lines: 40,
        size: () => size,
        color: false,
      )..measuring([for (var i = 0; i < 11; i++) 'b$i']);
      expect(out.toString(), isNot(contains('more')));
      // Shorter: fewer benchmarks, and a line for the others.
      size = (columns: 100, lines: 16);
      r.redraw();
      expect([r.columns, r.lines], [100, 16]);
      expect(out.toString(), endsWith('   +4 more: 4 waiting\n'));
      // Narrower: the lines of 72 characters, the rules and the cell's,
      // each wrap onto two rows of 40, so clearing moves up over 18 rows
      // for the 15 lines.
      size = (columns: 40, lines: 16);
      final before = out.length;
      r.redraw();
      expect(out.toString().substring(before), startsWith('\x1b[18A\r\x1b[J'));
      // Unknown: the size stays.
      ({int columns, int lines})? unknown() => null;
      final kept = ProgressReporter(
        mode: ProgressMode.rich,
        out: StringBuffer(),
        state: ProgressState('full', 1),
        statistic: Statistic.median,
        clock: () => 0,
        columns: 50,
        lines: 20,
        size: unknown,
      )..redraw();
      expect([kept.columns, kept.lines], [50, 20]);
    });

    test('the one-line display, wrapped by a narrower terminal, clears', () {
      var size = (columns: 100, lines: 3);
      final out = StringBuffer();
      final r = ProgressReporter(
        mode: ProgressMode.rich,
        out: out,
        state: ProgressState('full', 1),
        statistic: Statistic.median,
        clock: () => 0,
        columns: 100,
        lines: 3,
        size: () => size,
      )..startProcess(1);
      final line = out.toString();
      expect(line, isNot(contains('\n')));
      // On 10 columns, the line takes this many more rows.
      size = (columns: 10, lines: 3);
      r.clear();
      expect(out.toString().substring(line.length),
          '\x1b[${(line.length - 1) ~/ 10}A\r\x1b[J');
    });

    test('draws over itself, and clears when done', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out)..startProcess(1);
      final first = out.toString();
      expect(first, startsWith(' ─'));
      final height = '\n'.allMatches(first).length;
      r.measuring(['a']);
      expect(out.toString().substring(first.length),
          startsWith('\x1b[${height}A\r\x1b[J'));
      r.finish();
      expect(out.toString(), contains('\x1b[Jmicrobench: 0 cells in 0:0'));
    });

    test('falls back to one line when the terminal is too short', () {
      final out = StringBuffer();
      reporter(ProgressMode.rich, out, lines: 3).startProcess(1);
      expect(out.toString(), startsWith('cell 1  - 0:00 elapsed'));
      expect(out.toString(), isNot(contains('\n')));
    });

    test('an opened benchmark waits while the next one sets up', () {
      final out = StringBuffer();
      ProgressReporter(
        mode: ProgressMode.rich,
        out: out,
        state: ProgressState('standard', 1),
        statistic: Statistic.median,
        clock: () => 0,
        color: false,
      )
        ..startProcess(1)
        ..cellsStarting('T', 'g', 'c', ['a', 'b'])
        ..measuring(['a', 'b'])
        ..opening(0)
        ..opening(1);
      final last = out.toString().split('\x1b[J').last;
      expect(last, contains('○ a  waiting'));
      expect(last, contains('○ b  setting up'));
    });

    test('console text goes between clearing and drawing again', () {
      final out = StringBuffer();
      final console = StringBuffer();
      final r = ProgressReporter(
        mode: ProgressMode.rich,
        out: out,
        console: console,
        state: ProgressState('standard', 1),
        statistic: Statistic.median,
        clock: () => 0,
        color: false,
      )..startProcess(1);
      final before = out.length;
      r.console('table\n');
      expect(console.toString(), 'table\n');
      expect(out.toString().substring(before), startsWith('\x1b['));
      expect(out.toString().substring(before), contains(' microbench'));
    });
  });

  group('in another isolate', () {
    test('ProgressMessages tells a reporter everything, in order', () async {
      final direct = StringBuffer();
      final relayed = StringBuffer();
      final console = StringBuffer();
      ProgressReporter make(StringBuffer out) => ProgressReporter(
            mode: ProgressMode.rich,
            out: out,
            console: console,
            state: ProgressState('standard', 1),
            statistic: Statistic.median,
            clock: () => 0,
            color: false,
          );
      final reporter = make(relayed);
      final sent = <List<Object?>>[];
      var finished = false;
      final p = ProgressMessages((m) {
        sent.add(m);
        applyProgressMessage(reporter, m);
      }, (summary) async {
        finished = summary;
        await reporter.finish(summary: summary);
      });
      expect(p.redraws, isTrue);
      expect(p.drawsElsewhere, isTrue);
      void tell(Progress r) {
        r
          ..plannedCells(1)
          ..startProcess(1)
          ..cellsStarting('T', 'g', 'c', ['a'])
          ..measuring(['a'])
          ..opening(0)
          ..warming(0, 2, 1)
          ..warmed(0, 5)
          ..planned(7)
          ..round(0, 1, 1, false)
          ..sample(0, 1)
          ..finished(0)
          ..cellDone('a')
          ..childLine('{"b":[],"r":0,"R":0,"q":0,"v":false,"n":1}')
          ..tick()
          ..clear()
          ..redraw()
          ..console('text\n')
          ..endProcess(1);
      }

      tell(p);
      await p.finish();
      final mirror = make(direct);
      tell(mirror);
      await mirror.finish();
      // Drawn the same either way; a tick sends nothing.
      expect(relayed.toString(), direct.toString());
      expect(sent.map((m) => m.first), isNot(contains('tick')));
      expect(finished, isTrue);
      expect(console.toString(), 'text\ntext\n');
    });

    test('an unknown message is an error', () {
      final r = reporter(ProgressMode.rich, StringBuffer());
      expect(
          () => applyProgressMessage(r, ['nonsense']),
          // The platform writes the list after the message.
          throwsWith<ArgumentError>(startsWith(
              'Invalid argument (message): not a progress message: ')));
    });
  });

  group('one-line display, when the panel does not fit', () {
    test('says what is going on, in ASCII', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out, processes: 2, lines: 1)
        ..startProcess(1);
      r
        ..cellsStarting('T', 'g', 'c', ['a'])
        ..measuring(['a']);
      expect(r.progressLine(0), startsWith('[1/2] cell 1 T / g / c - 0:'));
      r.warming(0, 1, 1);
      expect(r.progressLine(0), contains(' - a warming up - '));
      r.round(0, 4, 2, false);
      expect(r.progressLine(0), contains(' - a round 1/4 - '));
      r.finished(0);
      expect(r.progressLine(0), isNot(contains(' a ')));
      final text = out.toString();
      expect(text.codeUnits.every((c) => c < 0x7F), isTrue);
      expect(text, isNot(contains('\x1b')));
    });

    test('rewrites itself, cut to the width', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.rich, out, columns: 20, lines: 1)
        ..startProcess(1);
      final first = out.toString();
      expect(first.length, 19);
      r.tick();
      // Erased with spaces, not by moving up lines as the panel is.
      expect(out.toString().substring(19), startsWith('\r${' ' * 19}\r'));
    });
  });

  group('child mode', () {
    test('sends its state as prefixed JSON lines', () {
      final out = StringBuffer();
      final r = reporter(ProgressMode.child, out)..startProcess(1);
      measureCell(r);
      r.finish();
      final lines = out.toString().trim().split('\n');
      expect(lines, everyElement(startsWith(childLinePrefix)));
      final last = jsonDecode(lines.last.substring(childLinePrefix.length))
          as Map<String, Object?>;
      expect(last['n'], 2);
      expect(last['d'], 'T / g / c / b');
      expect(r.redraws, isFalse);
    });

    test('samples at most every 250 ms, phase changes at once', () {
      final out = StringBuffer();
      var now = 0;
      final r = ProgressReporter(
        mode: ProgressMode.child,
        out: out,
        state: ProgressState('', 1),
        statistic: Statistic.median,
        clock: () => now,
      )..startProcess(1);
      int count() => '\n'.allMatches(out.toString()).length;
      expect(count(), 1);
      // Each of these may come right before a long call (a slow setup or
      // run) that blocks any later redraw, so none waits its turn.
      r
        ..measuring(['a'])
        ..opening(0)
        ..warmed(0, 1)
        ..round(1, 2, 1, false);
      expect(count(), 5);
      now = 100000;
      r
        ..warming(0, 1, 1)
        ..sample(0, 1);
      expect(count(), 5);
      now = 300000;
      r.sample(0, 1);
      expect(count(), 6);
      r
        ..finished(0)
        ..cellDone('a');
      expect(count(), 8);
    });
  });
}
