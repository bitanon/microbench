// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The front ends: `benchmark` and `group`, `compare`, `matrix`, and
// `runMain` with its command-line options.

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/microbench.dart' as mb show group;
import 'package:microbench/src/suite.dart' show runDeclared;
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

/// Runs [declare] with [single] options and returns the declared tables.
Future<List<Comparison>> declared(void Function() declare, {StringSink? out}) {
  return BenchmarkSettings(options: single, out: out ?? StringBuffer())
      .apply(() {
    declare();
    return runDeclared();
  });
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
        out: StringBuffer(),
      );
      expect(t.columns, ['16B', '1KB']);
      expect(t.metric, same(Metric.throughput));
      expect(t.groups.single.rows.first.cells[1]!.size, 1024);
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

  group('benchmark and group', () {
    test('nothing declared, no tables', () async {
      expect(await runDeclared(), isEmpty);
    });

    test('groups, nesting and throughput', () async {
      final out = StringBuffer();
      final tables = await declared(() {
        mb.group('outer', () {
          mb.group('inner', () {
            benchmark('a', () => 1, size: 4);
          });
          benchmark('b', () async => 2, size: 4);
        });
      }, out: out);
      final table = tables.single;
      expect(table.metric, same(Metric.throughput));
      expect([for (final g in table.groups) g.name], ['outer inner', 'outer']);
      expect(out.toString(), contains('outer inner  Throughput'));
    });

    test('ungrouped benchmarks, rate, setup and teardown', () async {
      final calls = <String>[];
      final tables = await declared(() {
        benchmark('x', () => 1,
            setup: () => calls.add('setup'),
            teardown: () => calls.add('teardown'));
      });
      expect(tables.single.metric, same(Metric.rate));
      expect(tables.single.groups.single.name, 'Benchmarks');
      expect(calls, ['setup', 'teardown']);
    });

    test('columns: rows by name, columns in the order declared', () async {
      final tables = await declared(() {
        mb.group('g', () {
          for (final n in [1024, 32]) {
            benchmark('a', () => 'x' * n, size: n, column: '${n}B');
            benchmark('b', () async => List.filled(n, 0),
                size: n, column: '${n}B');
          }
          // Declared only for one column: the other cell is left empty.
          benchmark('c', () => 1, size: 1, column: '32B');
        });
      });
      final table = tables.single;
      expect(table.columns, ['1024B', '32B']);
      expect(table.metric, same(Metric.throughput));
      final rows = table.groups.single.rows;
      expect([for (final r in rows) r.name], ['a', 'b', 'c']);
      expect(rows[2].cells[0], isNull);
      expect(rows[2].cells[1], isNotNull);
    });

    test('groups of a different shape get tables of their own', () async {
      final tables = await declared(() {
        mb.group('sized', () => benchmark('a', () => 1, size: 4));
        mb.group('per input', () {
          benchmark('a', () => 1, column: 'x');
          benchmark('a', () => 1, column: 'y');
        });
        mb.group('sized too', () => benchmark('b', () => 1, size: 8));
      });
      expect(tables, hasLength(2));
      expect(
          [for (final g in tables[0].groups) g.name], ['sized', 'sized too']);
      expect(tables[0].columns, ['Throughput']);
      expect(tables[1].columns, ['x', 'y']);
      expect(tables[1].metric, same(Metric.rate));
    });

    test('a run declared twice in one cell is an error', () async {
      await expectLater(
        declared(() {
          benchmark('a', () => 1, column: 'x');
          benchmark('a', () => 2, column: 'x');
        }),
        throwsArgumentError,
      );
    });

    test('runs on its own after the current code', () async {
      final out = StringBuffer();
      BenchmarkSettings(out: out, options: single).apply(() {
        benchmark('auto', () => 1);
      });
      for (var i = 0; i < 200 && out.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(out.toString(), contains('auto'));
    });

    test('inside runMain, waits for the body even across awaits', () async {
      final tables = <Comparison>[];
      await BenchmarkSettings(
        out: StringBuffer(),
        options: single,
        onComparison: tables.add,
      ).apply(() => runMain([], () async {
            benchmark('declared', () => 1);
            // The after-main timer would fire here if it were scheduled.
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await compare('compared', {'x': () => 1});
          }));
      // The comparison first, then the declared benchmarks, both inside
      // runMain: none was measured outside it.
      expect([for (final t in tables) t.groups.single.name],
          ['compared', 'Benchmarks']);
    });
  });

  group('runMain', () {
    Future<BenchmarkSettings> settingsFor(List<String> args,
        [BenchmarkSettings outer = const BenchmarkSettings()]) async {
      late BenchmarkSettings seen;
      await outer
          .apply(() => runMain(args, () => seen = BenchmarkSettings.current));
      return seen;
    }

    test('passes options to the body through settings', () async {
      var s = await settingsFor(
          ['--quick', '--verify', '--filter=x', '--format=md']);
      expect(s.options, same(BenchmarkOptions.quick));
      expect(s.verify, isTrue);
      expect(s.filter!.pattern, 'x');
      expect(s.renderer, isA<MarkdownTableRenderer>());

      s = await settingsFor(['--thorough', '--processes=1', '--format=html']);
      expect(s.options, same(BenchmarkOptions.thorough));
      expect(s.renderer, isA<HtmlTableRenderer>());

      s = await settingsFor(['--format=json']);
      expect(s.options, isNull);
      expect(s.renderer, isA<JsonTableRenderer>());

      s = await settingsFor(['--format=text']);
      expect(s.renderer, isA<TextTableRenderer>());

      s = await settingsFor([]);
      expect(s.renderer, isNull);
      expect(s.verify, isFalse);
    });

    test('--statistic applies to the preset, else the enclosing options',
        () async {
      var s =
          await settingsFor(['--thorough', '--processes=1', '--statistic=p10']);
      expect(s.options!.statistic, Statistic.p10);
      expect(s.options!.samples, BenchmarkOptions.thorough.samples);

      s = await settingsFor(['--statistic=mean']);
      expect(s.options!.statistic, Statistic.mean);
      expect(s.options!.samples, BenchmarkOptions.standard.samples);

      s = await settingsFor(
          ['--statistic=median'], const BenchmarkSettings(options: single));
      expect(s.options!.statistic, Statistic.median);
      expect(s.options!.samples, single.samples);
    });

    test('--batch sets the batch target in milliseconds', () async {
      var s = await settingsFor(['--thorough', '--processes=1', '--batch=200']);
      expect(s.options!.batchTarget, const Duration(milliseconds: 200));
      expect(s.options!.samples, BenchmarkOptions.thorough.samples);
      expect(s.options!.statistic, BenchmarkOptions.thorough.statistic);

      s = await settingsFor(['--batch=0.5', '--statistic=p10']);
      expect(s.options!.batchTarget, const Duration(microseconds: 500));
      expect(s.options!.statistic, Statistic.p10);
      expect(s.options!.samples, BenchmarkOptions.standard.samples);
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

      final s =
          await settingsFor(['--quick', '--filter=b', '--format=text'], outer);
      expect(s.options, same(BenchmarkOptions.quick));
      expect(s.filter!.pattern, 'b');
      expect(s.renderer, isA<TextTableRenderer>());
    });

    test('a registered format name picks its renderer', () async {
      const csv = _CsvRenderer();
      const outer = BenchmarkSettings(formats: {'csv': csv});
      final s = await settingsFor(['--format=csv'], outer);
      expect(s.renderer, same(csv));
      expect(s.formats, const {'csv': csv});
      // A registered name replaces a built-in of the same name.
      final t = await settingsFor(
          ['--format=text'], const BenchmarkSettings(formats: {'text': csv}));
      expect(t.renderer, same(csv));
    });

    test('help does not run the body', () async {
      var ran = false;
      await runMain(['--help'], () => ran = true);
      await runMain(['-h'], () => ran = true);
      expect(ran, isFalse);
    });
  });
}
