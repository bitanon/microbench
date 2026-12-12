// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// runMain's options that work on every platform. The native ones
// (--processes, --progress, --out, --save, exit codes) are in
// run_main_io_test.dart.

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/run_main.dart'
    show effectiveArgs, environmentSettings, shareOptions;
import 'package:test/test.dart';

import 'utils.dart';

/// The settings the body of `runMain(args, ...)` sees inside [outer].
Future<BenchmarkSettings> settingsFor(List<String> args,
    [BenchmarkSettings outer = const BenchmarkSettings()]) async {
  late BenchmarkSettings seen;
  await quiet(() =>
      outer.apply(() => runMain(args, () => seen = BenchmarkSettings.current)));
  return seen;
}

void main() {
  group('runMain options', () {
    test('--quick, --verify, --filter and --format=md', () async {
      final s = await settingsFor(
          ['--quick', '--verify', '--filter=x', '--format=md']);
      expect(s.options, same(BenchmarkOptions.quick));
      expect(s.verify, isTrue);
      expect(s.filter!.pattern, 'x');
      expect(s.renderer, isA<MarkdownTableRenderer>());
    });

    test('--filter ignores case', () async {
      final s = await settingsFor(['--filter=^utf8 / encode']);
      expect(s.includes(null, 'UTF8', 'Encode'), isTrue);
      expect(s.includes(null, 'UTF16', 'Encode'), isFalse);
    });

    test('--full and --format=html', () async {
      final s = await settingsFor(['--full', '--processes=1', '--format=html']);
      expect(s.options, same(BenchmarkOptions.full));
      expect(s.renderer, isA<HtmlTableRenderer>());
    });

    test('--format=json and --format=text', () async {
      var s = await settingsFor(['--format=json']);
      expect(s.options, isNull);
      expect(s.renderer, isA<JsonTableRenderer>());
      s = await settingsFor(['--format=text']);
      expect(s.renderer, isA<TextTableRenderer>());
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
      expect(s.options!.samples, BenchmarkOptions.full.samples);

      s = await settingsFor(['--statistic=mean']);
      expect(s.options!.statistic, Statistic.mean);
      expect(s.options!.samples, BenchmarkOptions.standard.samples);

      s = await settingsFor(
          ['--statistic=median'], const BenchmarkSettings(options: single));
      expect(s.options!.statistic, Statistic.median);
      expect(s.options!.samples, single.samples);
    });

    test('--batch sets the batch target in milliseconds', () async {
      var s = await settingsFor(['--full', '--processes=1', '--batch=200']);
      expect(s.options!.batchTarget, const Duration(milliseconds: 200));
      expect(s.options!.samples, BenchmarkOptions.full.samples);
      expect(s.options!.statistic, BenchmarkOptions.full.statistic);

      s = await settingsFor(['--batch=0.5', '--statistic=p10']);
      expect(s.options!.batchTarget, const Duration(microseconds: 500));
      expect(s.options!.statistic, Statistic.p10);
      expect(s.options!.samples, BenchmarkOptions.standard.samples);
    });

    test('a registered format name picks its renderer', () async {
      const csv = CsvRenderer();
      final s = await settingsFor(
          ['--format=csv'], const BenchmarkSettings(formats: {'csv': csv}));
      expect(s.renderer, same(csv));
      expect(s.formats, const {'csv': csv});
    });

    test('a registered name replaces a built-in of the same name', () async {
      const csv = CsvRenderer();
      final s = await settingsFor(
          ['--format=text'], const BenchmarkSettings(formats: {'text': csv}));
      expect(s.renderer, same(csv));
    });
  });

  group('runMain and enclosing settings', () {
    final out = StringBuffer();
    final seen = <Comparison>[];
    final outer = BenchmarkSettings(
      options: single,
      filter: RegExp('a'),
      renderer: const MarkdownTableRenderer(),
      out: out,
      verify: true,
      onComparison: seen.add,
    );

    test('without arguments, the body gets the enclosing settings', () async {
      BenchmarkSettings? inner;
      await quiet(() => outer.apply(() => runMain([], () async {
            inner = BenchmarkSettings.current;
            await compare('x', {'a': () => 1});
          })));
      expect(inner!.options, same(single));
      expect(inner!.filter!.pattern, 'a');
      expect(inner!.renderer, isA<MarkdownTableRenderer>());
      expect(inner!.out, same(out));
      expect(inner!.verify, isTrue);
      expect(seen, hasLength(1));
      expect(out.toString(), startsWith('| Benchmark'));
    });

    test('arguments override the enclosing settings', () async {
      final s =
          await settingsFor(['--quick', '--filter=b', '--format=text'], outer);
      expect(s.options, same(BenchmarkOptions.quick));
      expect(s.filter!.pattern, 'b');
      expect(s.renderer, isA<TextTableRenderer>());
    });
  });

  group('runMain --help', () {
    test('does not run the body', () async {
      var ran = false;
      await quiet(() => runMain(['--help'], () => ran = true));
      await quiet(() => runMain(['-h'], () => ran = true));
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
          same(BenchmarkOptions.quick));
      final median = environmentSettings(const ['--statistic=median']).options!;
      expect(median.statistic, Statistic.median);
      expect(median.samples, BenchmarkOptions.standard.samples);
    });

    test('the program\'s own arguments after -- are not options', () {
      expect(
          environmentSettings(const ['--quick', '--', 'x', '--nope']).options,
          same(BenchmarkOptions.quick));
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
      '--batch=0',
      '--batch=-5',
      '--batch=fast',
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

  group('shareOptions', () {
    test('one process keeps the options', () {
      expect(
          shareOptions(BenchmarkOptions.full, 1), same(BenchmarkOptions.full));
    });

    test('splits the samples, rounds and time cap, keeps the rest', () {
      const full = BenchmarkOptions.full;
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
          shareOptions(const BenchmarkOptions(samples: 2, rounds: 4), 5);
      expect(tinyShare.samples, 1);
      expect(tinyShare.rounds, 2);
      expect(shareOptions(const BenchmarkOptions(rounds: 1), 5).rounds, 1);
    });
  });
}
