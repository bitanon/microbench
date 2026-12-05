// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/main/main.dart' show settingsFromArgs;
import 'package:microbench/suite.dart' as suite;
import 'package:test/test.dart';

import 'utils.dart';

/// A renderer of one's own, to check that `--format` can name it.
class _CsvRenderer extends TableRenderer {
  const _CsvRenderer();

  @override
  String header(Comparison table) => 'group,row,column\n';

  @override
  String group(Comparison table, ComparisonGroup group) => '';

  @override
  String footer(Comparison table) => '';
}

void main() {
  group('compare', () {
    test('prints a text table, rate by default', () async {
      final out = StringBuffer();
      final t = await compare(
        'join',
        {'a': () => 'x' * 10, 'b': () => 'x' * 10},
        options: single,
        out: out,
      );
      expect(t.metric, same(Metric.rate));
      expect(t.columns, ['Rate']);
      expect(t.groups.single.name, 'join');
      expect(out.toString(), startsWith('join  Rate'));
    });

    test('throughput with a size, and a given renderer', () async {
      final out = StringBuffer();
      final t = await compare(
        'copy',
        {
          'a': () => List.of(const [1, 2, 3])
        },
        size: 3,
        options: single,
        out: out,
        renderer: const MarkdownTableRenderer(),
      );
      expect(t.metric, same(Metric.throughput));
      expect(
          out.toString(), startsWith('| Benchmark | Variant | Throughput |'));
    });

    test('uses settings for output and options', () async {
      final out = StringBuffer();
      await BenchmarkSettings(out: out, options: single)
          .apply(() => compare('x', {'a': () => 1}));
      expect(out.toString(), startsWith('x '));
    });
  });

  group('matrix', () {
    test('one column per case, labeled by size', () async {
      final out = StringBuffer();
      final t = await matrix<List<int>>(
        'sum',
        cases: [List.filled(16, 1), List.filled(1024, 1)],
        size: (data) => data.length,
        variants: {
          'loop': (data) {
            var s = 0;
            for (final x in data) {
              s += x;
            }
            return s;
          },
          'fold': (data) => data.fold<int>(0, (a, b) => a + b),
        },
        options: single,
        verify: true,
        out: out,
      );
      expect(t.columns, ['16B', '1KB']);
      expect(t.metric, same(Metric.throughput));
      final loop = t.groups.single.rows.first;
      expect(loop.cells[1]!.size, 1024);
    });

    test('labels by toString without a size, or by label', () async {
      final t = await matrix<int>(
        'n',
        cases: [1, 2],
        variants: {'id': (n) => n},
        options: single,
        out: StringBuffer(),
      );
      expect(t.columns, ['1', '2']);
      expect(t.metric, same(Metric.rate));
      final u = await matrix<int>(
        'n',
        cases: [1],
        label: (n) => 'n=$n',
        variants: {'id': (n) => n},
        metric: Metric.runtime,
        options: single,
        out: StringBuffer(),
      );
      expect(u.columns, ['n=1']);
      expect(u.metric, same(Metric.runtime));
    });
  });

  group('suite', () {
    test('runRegistered with nothing declared', () async {
      expect(await suite.runRegistered(), isNull);
    });

    test('columns give one column per label, in the first row order', () async {
      final table = await const BenchmarkSettings(options: single).apply(() {
        suite.group('g', () {
          suite.benchmarkColumns('a', {
            '1KB': () => 'x' * 1024,
            '32B': () => 'x' * 32,
          }, sizes: [
            1024,
            32
          ]);
          suite.benchmarkColumns('b', {
            '1KB': () => List.filled(1024, 0),
            '32B': () => List.filled(32, 0),
          }, sizes: [
            1024,
            32
          ]);
        });
        return suite.runRegistered();
      });
      expect(table!.columns, ['1KB', '32B']);
      expect(table.metric, same(Metric.throughput));
      expect([for (final r in table.groups.single.rows) r.name], ['a', 'b']);
      expect(table.groups.single.rows.first.cells, hasLength(2));
    });

    test('columns accept async runs', () async {
      final table = await const BenchmarkSettings(options: single).apply(() {
        suite.group('g', () {
          suite.benchmarkColumns('a', {
            'x': () async => 1,
            'y': () async => 2,
          }, sizes: [
            4,
            4
          ]);
          suite.benchmarkColumns('b', {
            'x': () => Future.value(1),
            'y': () async => 2,
          }, sizes: [
            4,
            4
          ]);
        });
        return suite.runRegistered();
      });
      expect(table!.groups.single.rows, hasLength(2));
      expect(table.groups.single.rows.first.cells, hasLength(2));
    });

    test('columns without sizes rank by rate', () async {
      final table = await const BenchmarkSettings(options: single).apply(() {
        suite.benchmarkColumns('a', {'x': () => 1, 'y': () => 2});
        return suite.runRegistered();
      });
      expect(table!.metric, same(Metric.rate));
    });

    test('columns reject a mismatched size list', () {
      expect(
        () => suite.benchmarkColumns('a', {'x': () => 1}, sizes: [1, 2]),
        throwsArgumentError,
      );
    });

    test('groups, nesting and throughput', () async {
      final out = StringBuffer();
      final table =
          await BenchmarkSettings(out: out, options: single).apply(() {
        suite.group('outer', () {
          suite.group('inner', () {
            suite.benchmark('a', () => 1, size: 4);
          });
          suite.benchmark('b', () async => 2, size: 4);
        });
        return suite.runRegistered();
      });
      expect(table!.metric, same(Metric.throughput));
      expect([for (final g in table.groups) g.name], ['outer inner', 'outer']);
      expect(out.toString(), contains('outer inner  Throughput'));
    });

    test('ungrouped benchmarks, rate, setup and teardown', () async {
      final calls = <String>[];
      final table =
          await const BenchmarkSettings(options: single).apply(() async {
        suite.benchmark(
          'x',
          () => 1,
          setup: () => calls.add('setup'),
          teardown: () => calls.add('teardown'),
        );
        return suite.runRegistered();
      });
      expect(table!.metric, same(Metric.rate));
      expect(table.groups.single.name, 'Benchmarks');
      expect(calls, ['setup', 'teardown']);
    });

    test('runSuite reads options and runs what the body declares', () async {
      final out = StringBuffer();
      BenchmarkSettings? seen;
      await BenchmarkSettings(out: out).apply(() => suite.runSuite(
            ['--quick', '--filter=kept'],
            () {
              seen = BenchmarkSettings.current;
              suite.group('g', () {
                suite.benchmark('kept', () => 1);
                suite.benchmark('dropped', () => 2);
              });
            },
          ));
      expect(seen!.options, same(BenchmarkOptions.quick));
      expect(await suite.runRegistered(), isNull); // already run
    });

    test('runs on its own after the current code', () async {
      final out = StringBuffer();
      BenchmarkSettings(out: out, options: single).apply(() {
        suite.benchmark('auto', () => 1);
      });
      for (var i = 0; i < 200 && out.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(out.toString(), contains('auto'));
    });
  });

  group('runMain', () {
    test('passes options to the body through settings', () async {
      BenchmarkSettings? seen;
      Future<void> run(List<String> args) =>
          runMain(args, () => seen = BenchmarkSettings.current);

      await run(['--quick', '--verify', '--filter=x', '--format=md']);
      expect(seen!.options, same(BenchmarkOptions.quick));
      expect(seen!.verify, isTrue);
      expect(seen!.filter!.pattern, 'x');
      expect(seen!.renderer, isA<MarkdownTableRenderer>());

      await run(['--thorough', '--format=html']);
      expect(seen!.options, same(BenchmarkOptions.thorough));
      expect(seen!.renderer, isA<HtmlTableRenderer>());

      await run(['--format=json']);
      expect(seen!.options, isNull);
      expect(seen!.renderer, isA<JsonTableRenderer>());

      await run([]);
      expect(seen!.renderer, isA<TextTableRenderer>());
      expect(seen!.verify, isFalse);
    });

    test('falls back to enclosing settings', () async {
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
      BenchmarkSettings? inner;
      await outer.apply(() => runMain([], () async {
            inner = BenchmarkSettings.current;
            await compare('x', {'a': () => 1});
          }));
      expect(inner!.options, same(single));
      expect(inner!.filter!.pattern, 'a');
      expect(inner!.renderer, isA<MarkdownTableRenderer>());
      expect(inner!.out, same(out));
      expect(inner!.verify, isTrue);
      expect(seen, hasLength(1));
      expect(out.toString(), startsWith('| Benchmark'));

      await outer.apply(() => runMain(
          ['--quick', '--filter=b', '--format=text'],
          () => inner = BenchmarkSettings.current));
      expect(inner!.options, same(BenchmarkOptions.quick));
      expect(inner!.filter!.pattern, 'b');
      expect(inner!.renderer, isA<TextTableRenderer>());
    });

    test('parseSettings reads a command line', () {
      final s = parseSettings(const ['--quick', '--filter=a', '--format=md']);
      expect(s.options, same(BenchmarkOptions.quick));
      expect(s.filter!.pattern, 'a');
      expect(s.renderer, isA<MarkdownTableRenderer>());
      expect(parseSettings(const ['--verify']).verify, isTrue);
      expect(parseSettings(const []).options, isNull);
    });

    test('settingsFromArgs falls back to defaults on bad options', () {
      expect(settingsFromArgs(const ['--quick']).options,
          same(BenchmarkOptions.quick));
      for (final bad in [
        '',
        '--nope',
        '--format=nope',
        '--help',
      ]) {
        final s = settingsFromArgs([bad]);
        expect(s.options, isNull, reason: bad);
        expect(s.filter, isNull, reason: bad);
        expect(s.verify, isFalse, reason: bad);
      }
    });

    test('parseSettings rejects bad options', () {
      expect(
          () => parseSettings(const ['--format=nope']), throwsFormatException);
      expect(() => parseSettings(const ['--bogus']), throwsFormatException);
      expect(() => parseSettings(const ['--help']), throwsFormatException);
    });

    test('a custom format name picks the registered renderer', () {
      const csv = _CsvRenderer();
      final s = parseSettings(
        const ['--format=csv'],
        formats: const {'csv': csv},
      );
      expect(s.renderer, same(csv));
      expect(s.formats, const {'csv': csv});
      expect(
        () => parseSettings(const ['--format=csv']),
        throwsFormatException,
      );
      // A registered name replaces a built-in of the same name.
      expect(
        parseSettings(const ['--format=text'], formats: const {'text': csv})
            .renderer,
        same(csv),
      );
    });

    test('help does not run the body', () async {
      var ran = false;
      await runMain(['--help'], () => ran = true);
      await runMain(['-h'], () => ran = true);
      expect(ran, isFalse);
    });
  });
}
