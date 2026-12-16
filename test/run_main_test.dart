// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// microbench's options that work on every platform. The native ones
// (--processes, --progress, --out, --save, exit codes) are in
// run_main_io_test.dart.

import 'dart:async';

import 'package:microbench/microbench.dart';
import 'package:microbench/src/args.dart';
import 'package:microbench/src/run_main.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// The settings the body of `microbench(args, ...)` sees inside [outer].
Future<RunSettings> settingsFor(List<String> args,
    [RunSettings outer = const RunSettings()]) async {
  late RunSettings seen;
  await quiet(() =>
      outer.apply(() => microbench(args, () => seen = RunSettings.current)));
  return seen;
}

void main() {
  group('microbench options', () {
    test('--quick, --verify, --filter and --format=md', () async {
      final s = await settingsFor(
          ['--quick', '--verify', '--filter=x', '--format=md']);
      expect(s.options, same(MeasureOptions.quick));
      expect(s.verify, isTrue);
      expect(s.filter!.pattern, 'x');
      expect(s.renderer, isA<MarkdownRenderer>());
    });

    test('--filter ignores case', () async {
      final s = await settingsFor(['--filter=^utf8 / encode']);
      expect(s.includes(null, 'UTF8', 'Encode'), isTrue);
      expect(s.includes(null, 'UTF16', 'Encode'), isFalse);
    });

    test('--full and --format=html', () async {
      final s = await settingsFor(['--full', '--processes=1', '--format=html']);
      expect(s.options, same(MeasureOptions.full));
      expect(s.renderer, isA<HtmlRenderer>());
    });

    test('--format=json and --format=text', () async {
      var s = await settingsFor(['--format=json']);
      expect(s.options, isNull);
      expect(s.renderer, isA<JsonRenderer>());
      s = await settingsFor(['--format=text']);
      expect(s.renderer, isA<TextRenderer>());
    });

    test('no arguments: nothing set', () async {
      final s = await settingsFor([]);
      expect(s.renderer, isNull);
      expect(s.verify, isFalse);
    });

    test('--statistic applies to the preset, else the enclosing options',
        () async {
      var s = await settingsFor(['--full', '--processes=1', '--statistic=p10']);
      expect(s.options!.statistic, Statistic.p10);
      expect(s.options!.samples, MeasureOptions.full.samples);

      s = await settingsFor(['--statistic=mean']);
      expect(s.options!.statistic, Statistic.mean);
      expect(s.options!.samples, MeasureOptions.standard.samples);

      s = await settingsFor(
          ['--statistic=median'], const RunSettings(options: single));
      expect(s.options!.statistic, Statistic.median);
      expect(s.options!.samples, single.samples);
    });

    test('short forms: -q, -f and -p', () async {
      final s = await settingsFor(['-q', '-f', 'x', '-p1']);
      expect(s.options, same(MeasureOptions.quick));
      expect(s.filter!.pattern, 'x');
    });

    test('--samples and --warmup apply to the preset', () async {
      var s =
          await settingsFor(['--full', '-p1', '--samples=60', '--warmup=7']);
      expect(s.options!.samples, 60);
      expect(s.options!.warmup, const Duration(milliseconds: 7));
      expect(s.options!.rounds, MeasureOptions.full.rounds);
      expect(s.options!.batchTarget, MeasureOptions.full.batchTarget);

      // Without a preset, the standard options; one round per sample at
      // most.
      s = await settingsFor(['--samples=2']);
      expect(s.options!.samples, 2);
      expect(s.options!.rounds, 2);
      expect(s.options!.warmup, MeasureOptions.standard.warmup);
      s = await settingsFor(['--warmup=1']);
      expect(s.options!.samples, MeasureOptions.standard.samples);
      expect(s.options!.warmup, const Duration(milliseconds: 1));
    });

    test('--units and --time-unit, else the enclosing settings', () async {
      var s = await settingsFor(['--units=bits', '--time-unit=ns']);
      expect(s.units, ByteUnits.bits);
      expect(s.timeUnit, TimeUnit.ns);

      s = await settingsFor([]);
      expect(s.units, isNull);
      expect(s.timeUnit, isNull);

      const outer = RunSettings(units: ByteUnits.iec, timeUnit: TimeUnit.ms);
      s = await settingsFor([], outer);
      expect(s.units, ByteUnits.iec);
      expect(s.timeUnit, TimeUnit.ms);
      s = await settingsFor(['--units=si', '--time-unit=auto'], outer);
      expect(s.units, ByteUnits.si);
      expect(s.timeUnit, TimeUnit.auto);
    });

    test('--format=gobench and csv', () async {
      var s = await settingsFor(['--format=gobench']);
      expect(s.renderer, isA<GoBenchRenderer>());
      s = await settingsFor(['--format=csv']);
      expect(s.renderer, isA<CsvRenderer>());
    });

    test('a registered format name picks its renderer', () async {
      const tsv = TsvRenderer();
      final s = await settingsFor(
          ['--format=tsv'], const RunSettings(formats: {'tsv': tsv}));
      expect(s.renderer, same(tsv));
      expect(s.formats, const {'tsv': tsv});
    });

    test('a registered name replaces a built-in of the same name', () async {
      const tsv = TsvRenderer();
      final s = await settingsFor(
          ['--format=text'], const RunSettings(formats: {'text': tsv}));
      expect(s.renderer, same(tsv));
    });
  });

  group('microbench and enclosing settings', () {
    final out = StringBuffer();
    final seen = <Comparison>[];
    final outer = RunSettings(
      options: single,
      filter: RegExp('a'),
      renderer: const MarkdownRenderer(),
      out: out,
      verify: true,
      onComparison: seen.add,
    );

    test('without arguments, the body gets the enclosing settings', () async {
      RunSettings? inner;
      await quiet(() => outer.apply(() => microbench([], () async {
            inner = RunSettings.current;
            await closures('x', {'a': () => 1});
          })));
      expect(inner!.options, same(single));
      expect(inner!.filter!.pattern, 'a');
      expect(inner!.renderer, isA<MarkdownRenderer>());
      expect(inner!.out, same(out));
      expect(inner!.verify, isTrue);
      expect(seen, hasLength(1));
      expect(out.toString(), startsWith('| Benchmark'));
    });

    test('arguments override the enclosing settings', () async {
      final s =
          await settingsFor(['--quick', '--filter=b', '--format=text'], outer);
      expect(s.options, same(MeasureOptions.quick));
      expect(s.filter!.pattern, 'b');
      expect(s.renderer, isA<TextRenderer>());
    });
  });

  group('microbench --list', () {
    test('the rows --filter matches, measuring nothing and running no hook',
        () async {
      final log = <String>[];
      final out = StringBuffer();
      var runs = 0;
      await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['--list', '--filter=a'],
            () async {
              setupAll(() => log.add('setupAll'));
              suite('s', () {
                setup(() => log.add('setup'));
                benchmark('a', () => runs++);
                benchmark('b', () => runs++);
                suite('inner', () => benchmark('ab', () => runs++));
              });
              await compareTable(title: 'T', columns: [
                'x',
                'y'
              ], suites: {
                'g': (_) => [
                      SyncBenchmark.from('a1', () => runs++),
                      SyncBenchmark.from('c', () => runs++),
                    ],
              });
              // The program's own text is left out of the list.
              print('printed');
              RunSettings.current.out!.writeln('## Written');
            },
          )));
      expect(out.toString(), 'T / g / a1\ns / a\ns inner / ab\n');
      expect(runs, 0);
      expect(log, isEmpty);
    });

    test('-l; the list stops where the program measures by itself', () async {
      final out = StringBuffer();
      var runs = 0;
      await quiet(() => RunSettings(out: out).apply(() => microbench(
            ['-l'],
            () async {
              await compareTable(columns: ['x'], suites: oneRow(1));
              SyncBenchmark.from('own', () => runs++).measureSync(single);
              await compareTable(
                  title: 'never', columns: ['x'], suites: oneRow(1));
            },
          )));
      expect(
          out.toString(),
          'g / r\nmicrobench: the program measures outside a table here, so '
          'the list stops\n');
      expect(runs, 0);
    });

    test('a failing program fails as it would when measured', () async {
      await expectLater(
          quiet(() => RunSettings(out: StringBuffer()).apply(
              () => microbench(['--list'], () => throw StateError('broken')))),
          throwsStateError);
    });
  });

  group('microbench --help', () {
    test('does not run the body', () async {
      var ran = false;
      await quiet(() => microbench(['--help'], () => ran = true));
      await quiet(() => microbench(['-h'], () => ran = true));
      await quiet(() => microbench(['--version'], () => ran = true));
      await quiet(() => microbench(['-V'], () => ran = true));
      expect(ran, isFalse);
    });
  });

  group('effectiveArgs', () {
    test('the arguments given win over everything', () {
      expect(effectiveArgs(['a'], '["b"]'), ['a']);
      expect(effectiveArgs(['--y'], '', '--quick'), ['--y']);
    });

    test('without arguments, the microbench.args define as a JSON list', () {
      expect(effectiveArgs([], '["b", 1]'), ['b', '1']);
      expect(effectiveArgs([], '["--x"]', '--quick'), ['--x']);
    });

    test('then MICROBENCH_ARGS, as a JSON list or split on spaces', () {
      expect(effectiveArgs([], '', '["--filter=a b", "--quick"]'),
          ['--filter=a b', '--quick']);
      expect(effectiveArgs([], '', ' --quick   --verify '),
          ['--quick', '--verify']);
    });

    test('nothing set, or only blanks: no arguments', () {
      expect(effectiveArgs([], ''), isEmpty);
      expect(effectiveArgs([], '', null), isEmpty);
      expect(effectiveArgs([], '', '  '), isEmpty);
    });

    test('rejects a define that is not a JSON list', () {
      expect(
          () => effectiveArgs([], '{"b": 1}'),
          throwsWith<FormatException>(
              'FormatException: Expected a JSON list\n{"b": 1}'));
    });
  });

  group('environmentSettings', () {
    test('reads the options of the arguments', () {
      expect(environmentSettings(const ['--quick']).options,
          same(MeasureOptions.quick));
      final median = environmentSettings(const ['--statistic=median']).options!;
      expect(median.statistic, Statistic.median);
      expect(median.samples, MeasureOptions.standard.samples);
    });

    test('the program\'s own arguments after -- are not options', () {
      expect(
          environmentSettings(const ['--quick', '--', 'x', '--nope']).options,
          same(MeasureOptions.quick));
    });

    test('nothing set in tests: no options', () {
      expect(environmentSettings().options, isNull);
    });

    for (final bad in [
      '',
      '--nope',
      '--format=nope',
      '--filter=(',
      '--statistic=mode',
      '--batch=200', // removed in 0.10.0
      '--help',
    ]) {
      test('falls back to the defaults on "$bad"', () {
        final s = environmentSettings([bad]);
        expect(s.options, isNull);
        expect(s.filter, isNull);
        expect(s.verify, isFalse);
      });
    }
  });

  group('checkReadable', () {
    ParsedArgs parsed(List<String> args) =>
        parseArgs(args, const [...programOptions, ...otherOptions]);

    test('refuses --baseline and --update where files cannot be read', () {
      for (final (name, advice) in [
        ('baseline', 'run the program with the microbench runner'),
        ('update', 'measure every suite again with --save'),
      ]) {
        expect(
            () => checkReadable(parsed(['--$name=a.jsonl']), readsFiles: false),
            throwsA(isA<FormatException>().having(
                (e) => e.message,
                'message',
                startsWith('--$name reads a file, which needs dart:io; on the '
                    'web, $advice'))));
      }
    });

    test('lets them be where files can be read, and the rest anywhere', () {
      checkReadable(parsed(['--baseline=a', '--update=b']), readsFiles: true);
      checkReadable(parsed(['--save=a', '-o', 'b.md']), readsFiles: false);
    });

    test('lets them be with --list, which reads neither', () {
      checkReadable(parsed(['--list', '--baseline=a', '--update=b']),
          readsFiles: false);
    });
  });

  group('baselineComparison', () {
    final diff = BenchmarkDiff([
      oneColumn('T', {'r': fixed(10)})
    ], [
      oneColumn('T', {'r': fixed(20)})
    ]);
    final text = '\nCompared with a.jsonl:\n\n${diff.render()}';

    test('follows a text, rich or Markdown report, in its format', () {
      expect(baselineComparison(diff, 'a.jsonl', const TextRenderer()),
          (text: text, aside: false));
      expect(baselineComparison(diff, 'a.jsonl', const RichRenderer()),
          (text: text, aside: false));
      expect(baselineComparison(diff, 'a.jsonl', const MarkdownRenderer()), (
        text: '\nCompared with `a.jsonl`:\n\n${diff.renderMarkdown()}',
        aside: false,
      ));
    });

    test('goes aside, as text, from a report other tools read', () {
      for (final renderer in [
        const JsonRenderer(),
        const CsvRenderer(),
        const GoBenchRenderer(),
        const HtmlRenderer(),
        const TsvRenderer(),
        null,
      ]) {
        expect(baselineComparison(diff, 'a.jsonl', renderer),
            (text: text, aside: true),
            reason: '$renderer');
      }
    });

    test('builtInRenderer names only the built-in formats', () {
      expect(builtInRenderer('md'), isA<MarkdownRenderer>());
      expect(builtInRenderer('json'), isA<JsonRenderer>());
      expect(builtInRenderer('rich'), isA<RichRenderer>());
      expect(builtInRenderer('tsv'), isNull);
    });
  });

  group('rich tables on a terminal', () {
    /// Standard output on a terminal of 120 columns, by default one that
    /// shows colors.
    OutputTerminal terminal({
      bool terminal = true,
      bool ansi = true,
      String? term = 'xterm-256color',
      bool ci = false,
      bool color = true,
    }) =>
        (
          terminal: terminal,
          ansi: ansi,
          columns: 120,
          term: term,
          ci: ci,
          color: color,
        );

    /// [body] with standard output on [t].
    T on<T>(OutputTerminal t, T Function() body) =>
        runZoned(body, zoneValues: {outputTerminalZoneKey: t});

    Matcher rich({required bool color, int? width = 120}) => isA<RichRenderer>()
        .having((r) => r.color, 'color', color)
        .having((r) => r.width, 'width', width);

    test('on a terminal that shows colors, sized to it', () {
      expect(on(terminal(), terminalRenderer), rich(color: true));
      // NO_COLOR keeps the layout.
      expect(on(terminal(color: false), terminalRenderer), rich(color: false));
    });

    test('not when piped, without ANSI, on a dumb terminal or in CI', () {
      for (final t in [
        terminal(terminal: false),
        terminal(ansi: false),
        terminal(term: 'dumb'),
        terminal(ci: true),
      ]) {
        expect(on(t, terminalRenderer), isNull, reason: '$t');
      }
    });

    test('--format=rich forces it, sized only on a terminal', () {
      expect(on(terminal(), () => rendererNamed('rich', const {})),
          rich(color: true));
      expect(
          on(terminal(terminal: false, color: false),
              () => rendererNamed('rich', const {})),
          rich(color: false, width: null));
      // A format of the program's own of that name comes first.
      expect(rendererNamed('rich', const {'rich': TsvRenderer()}),
          isA<TsvRenderer>());
    });

    test('microbench picks it when nothing else picks a format', () async {
      final t = terminal();
      expect((await on(t, () => settingsFor(['--quick']))).renderer,
          rich(color: true));
      expect((await on(t, () => settingsFor(['--format=text']))).renderer,
          isA<TextRenderer>());
      expect((await on(t, () => settingsFor(['--format=md']))).renderer,
          isA<MarkdownRenderer>());
      // Tables written elsewhere than standard output stay plain.
      expect(
          (await on(t, () => settingsFor([], RunSettings(out: StringBuffer()))))
              .renderer,
          isNull);
      // A renderer the program picks comes first.
      expect(
          (await on(
                  t,
                  () => settingsFor(
                      [], const RunSettings(renderer: JsonRenderer()))))
              .renderer,
          isA<JsonRenderer>());
    });
  });

  group('shareOptions', () {
    test('one process keeps the options', () {
      expect(shareOptions(MeasureOptions.full, 1), same(MeasureOptions.full));
    });

    test('splits the samples, rounds and time cap, keeps the rest', () {
      const full = MeasureOptions.full;
      final third = shareOptions(full, 3);
      expect(third.samples, 40);
      expect(third.rounds, 3);
      expect(third.duration, const Duration(microseconds: 3333333));
      expect(third.warmup, full.warmup);
      expect(third.batchTarget, full.batchTarget);
      expect(third.statistic, full.statistic);
    });

    test('at least one sample, and 2 rounds when there were 2 or more', () {
      final tinyShare =
          shareOptions(const MeasureOptions(samples: 2, rounds: 4), 5);
      expect(tinyShare.samples, 1);
      expect(tinyShare.rounds, 2);
      expect(shareOptions(const MeasureOptions(rounds: 1), 5).rounds, 1);
    });
  });
}
