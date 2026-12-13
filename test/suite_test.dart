// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:microbench/src/suite.dart' show runDeclared;
import 'package:test/test.dart';

import 'utils.dart';

/// Runs [declare] with [single] options and returns the declared tables.
Future<List<Comparison>> declared(void Function() declare, {StringSink? out}) {
  return RunSettings(options: single, out: out ?? StringBuffer()).apply(() {
    declare();
    return runDeclared();
  });
}

void main() {
  group('benchmark and suite', () {
    test('nothing declared: no tables', () async {
      expect(await runDeclared(), isEmpty);
    });

    test('nested suites join their names; a size means throughput', () async {
      final out = StringBuffer();
      final tables = await declared(() {
        suite('outer', () {
          suite('inner', () {
            benchmark('a', () => 1, size: 4);
          });
          benchmark('b', () async => 2, size: 4);
        });
      }, out: out);
      final table = tables.single;
      expect(table.metric, same(Metric.throughput));
      expect([for (final g in table.suites) g.name], ['outer inner', 'outer']);
      expect(out.toString(), contains('outer inner  Throughput'));
    });

    test('benchmarks outside any suite: a rate, with setup and teardown',
        () async {
      final calls = <String>[];
      final tables = await declared(() {
        benchmark('x', () => 1,
            setup: () => calls.add('setup'),
            teardown: () => calls.add('teardown'));
      });
      expect(tables.single.metric, same(Metric.rate));
      expect(tables.single.suites.single.name, 'Benchmarks');
      expect(calls, ['setup', 'teardown']);
    });

    test('columns: rows by name, columns in the order declared', () async {
      final tables = await declared(() {
        suite('g', () {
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
      final rows = table.suites.single.rows;
      expect([for (final r in rows) r.name], ['a', 'b', 'c']);
      expect(rows[2].cells[0], isNull);
      expect(rows[2].cells[1], isNotNull);
    });

    test('suites of a different shape get tables of their own', () async {
      final tables = await declared(() {
        suite('sized', () => benchmark('a', () => 1, size: 4));
        suite('per input', () {
          benchmark('a', () => 1, column: 'x');
          benchmark('a', () => 1, column: 'y');
        });
        suite('sized too', () => benchmark('b', () => 1, size: 8));
      });
      expect(tables, hasLength(2));
      expect(
          [for (final g in tables[0].suites) g.name], ['sized', 'sized too']);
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
        RunSettings(out: out, options: single).apply(() {
          benchmark('auto', () => 1);
        });
        for (var i = 0; i < 200 && out.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(out.toString(), contains('auto'));
    });

    test('inside microbench, after the body, even across awaits', () async {
      final tables = <Comparison>[];
      await quiet(() => RunSettings(
            out: StringBuffer(),
            options: single,
            onComparison: tables.add,
          ).apply(() => microbench([], () async {
                benchmark('declared', () => 1);
                // The after-main timer would fire here if it were scheduled.
                await Future<void>.delayed(const Duration(milliseconds: 20));
                await closures('compared', {'x': () => 1});
              })));
      // The comparison first, then the declared benchmarks, both inside
      // microbench: none was measured outside it.
      expect([for (final t in tables) t.suites.single.name],
          ['compared', 'Benchmarks']);
    });
  });

  group('setup, teardown, setupAll and teardownAll', () {
    test('run outer to inner, the benchmark innermost, then back', () async {
      final log = <String>[];
      await declared(() {
        setupAll(() => log.add('all program'));
        teardownAll(() => log.add('/all program'));
        suite('outer', () {
          setup(() => log.add('outer'));
          teardown(() => log.add('/outer'));
          setupAll(() => log.add('all outer'));
          teardownAll(() async => log.add('/all outer'));
          suite('inner', () {
            benchmark('a', () => 1,
                setup: () => log.add('a'), teardown: () => log.add('/a'));
            // Declared after the benchmark, it applies all the same.
            setup(() async => log.add('inner'));
            teardown(() => log.add('/inner 1'));
            teardown(() => log.add('/inner 2'));
          });
          setup(() => log.add('outer 2'));
        });
      });
      expect(log, [
        'all program',
        'all outer',
        'outer',
        'outer 2',
        'inner',
        'a',
        '/a',
        '/inner 2',
        '/inner 1',
        '/outer',
        '/all outer',
        '/all program',
      ]);
      // The program's hooks were for that run only.
      log.clear();
      await declared(() => benchmark('b', () => 1));
      expect(log, isEmpty);
    });

    test('setup per benchmark and column; setupAll once', () async {
      final log = <String>[];
      await declared(() {
        suite('s', () {
          setupAll(() => log.add('all'));
          setup(() => log.add('setup'));
          teardown(() => log.add('teardown'));
          teardownAll(() => log.add('/all'));
          for (final c in ['x', 'y']) {
            benchmark('a', () => 1, column: c);
            benchmark('b', () => 1, column: c);
          }
        });
        // A suite with no hooks is left alone.
        suite('t', () => benchmark('c', () => 1));
      });
      expect(log, [
        'all',
        ...['setup', 'setup', 'teardown', 'teardown'],
        ...['setup', 'setup', 'teardown', 'teardown'],
        '/all',
      ]);
    });

    test('a list made before each benchmark, as in package:benchmark',
        () async {
      List<int>? list;
      final tables = await declared(() {
        setup(() => list = List.generate(100000, (i) => i));
        teardown(() => list = null);
        benchmark('List(100k).forEach()', () => list!.forEach(consume));
      });
      expect(tables.single.suites.single.rows.single.cells.single, isNotNull);
      expect(list, isNull);
    });

    test(
        'a suite with nothing selected never starts; one with some '
        'selected ends with the run', () async {
      final log = <String>[];
      await RunSettings(
        options: single,
        out: StringBuffer(),
        filter: RegExp(r'/ a$'),
      ).apply(() {
        suite('none', () {
          setupAll(() => log.add('none'));
          teardownAll(() => log.add('/none'));
          benchmark('z', () => 1);
        });
        suite('some', () {
          setupAll(() => log.add('some'));
          teardownAll(() => log.add('/some'));
          benchmark('a', () => 1);
          benchmark('z', () => 1);
        });
        suite('later', () {
          setupAll(() => log.add('later'));
          benchmark('a', () => 1);
        });
        return runDeclared();
      });
      expect(log, ['some', 'later', '/some']);
    });

    test('a failing setup still ends the suites that started', () async {
      final log = <String>[];
      await expectLater(
        declared(() {
          suite('s', () {
            setupAll(() => log.add('all'));
            teardownAll(() => log.add('/all'));
            benchmark('a', () => 1, setup: () => throw StateError('boom'));
          });
        }),
        throwsStateError,
      );
      expect(log, ['all', '/all']);
    });

    test('in microbench, counting the cells runs none of them', () async {
      final log = <String>[];
      await quiet(() => RunSettings(out: StringBuffer(), options: single)
          .apply(() => microbench(['--progress=plain'], () {
                setupAll(() => log.add('all'));
                suite('s', () {
                  setup(() => log.add('setup'));
                  benchmark('a', () => 1);
                });
              })));
      expect(log, ['all', 'setup']);
    });

    test('declared in a plain main, they run with its benchmarks', () async {
      final log = <String>[];
      final out = StringBuffer();
      await quiet(() async {
        RunSettings(out: out, options: single).apply(() {
          setupAll(() => log.add('all'));
          benchmark('auto', () => 1);
        });
        for (var i = 0; i < 200 && out.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(log, ['all']);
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
