// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/microbench.dart' as mb show group;
import 'package:microbench/src/suite.dart' show runDeclared;
import 'package:test/test.dart';

import 'utils.dart';

/// Runs [declare] with [single] options and returns the declared tables.
Future<List<Comparison>> declared(void Function() declare, {StringSink? out}) {
  return BenchmarkSettings(options: single, out: out ?? StringBuffer())
      .apply(() {
    declare();
    return runDeclared();
  });
}

void main() {
  group('benchmark and group', () {
    test('nothing declared: no tables', () async {
      expect(await runDeclared(), isEmpty);
    });

    test('nested groups join their names; a size means throughput', () async {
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

    test('ungrouped benchmarks: a rate, with setup and teardown', () async {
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
  });

  group('when declared benchmarks run', () {
    test('on their own, after the current code', () async {
      final out = StringBuffer();
      // The run is scheduled in this zone, so quiet reaches it too.
      await quiet(() async {
        BenchmarkSettings(out: out, options: single).apply(() {
          benchmark('auto', () => 1);
        });
        for (var i = 0; i < 200 && out.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(out.toString(), contains('auto'));
    });

    test('inside runMain, after the body, even across awaits', () async {
      final tables = <Comparison>[];
      await quiet(() => BenchmarkSettings(
            out: StringBuffer(),
            options: single,
            onComparison: tables.add,
          ).apply(() => runMain([], () async {
                benchmark('declared', () => 1);
                // The after-main timer would fire here if it were scheduled.
                await Future<void>.delayed(const Duration(milliseconds: 20));
                await closures('compared', {'x': () => 1});
              })));
      // The comparison first, then the declared benchmarks, both inside
      // runMain: none was measured outside it.
      expect([for (final t in tables) t.groups.single.name],
          ['compared', 'Benchmarks']);
    });
  });

  group('benchmark rejection', () {
    test('a run declared twice in one cell', () async {
      await expectLater(
        declared(() {
          benchmark('a', () => 1, column: 'x');
          benchmark('a', () => 2, column: 'x');
        }),
        throwsWith<ArgumentError>('Invalid argument (benchmark): '
            'is declared twice: "Benchmarks / a / x"'),
      );
    });
  });
}
