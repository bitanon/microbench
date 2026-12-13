import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

// Every way the package offers to declare and measure work, from one
// benchmark to a whole table. It runs on the VM and on the web.

/// Sums with a loop; the measured work in this section.
int sumLoop(List<int> data) {
  var sum = 0;
  for (final x in data) {
    sum += x;
  }
  return sum;
}

/// Asynchronous work: a value behind a zero-delay future.
Future<int> sumLater(List<int> data) => Future<int>.value(sumLoop(data));

final _data = List<int>.generate(100, (i) => i);

Future<void> benchmarks() async {
  section('Benchmark classes');

  // Every way of building a Benchmark, measured alone.
  final sync =
      SyncBenchmark.from('sync closure', () => sumLoop(_data), size: size);
  final async = AsyncBenchmark.from('async closure', () async => sumLoop(_data),
      size: size);
  final all = <Benchmark>[
    sync,
    async,
    _MySync(size),
    _MyAsync(size),
    _Computed(1),
  ];
  for (final b in all) {
    final m = await b.measure(opts);
    checkThat('"${b.name}" measured', m.runtimeMicros > 0 && m.samples > 0,
        m.toString());
  }

  // measureSync measures without going through the event loop.
  checkThat('measureSync', _MySync(size).measureSync(opts).runtimeMicros > 0);

  // Setup and teardown run once, around the measurement, even when run()
  // throws.
  var setups = 0;
  var teardowns = 0;
  final withHooks = SyncBenchmark.from('hooks', () => 1, setup: () {
    setups++;
  }, teardown: () {
    teardowns++;
  });
  await withHooks.measure(opts);
  check('sync setup and teardown ran once', [setups, teardowns], [1, 1]);

  var asyncTeardown = 0;
  final asyncHooks =
      AsyncBenchmark.from('async hooks', () async => 1, teardown: () async {
    asyncTeardown++;
  });
  await asyncHooks.measure(opts);
  check('async teardown ran once', asyncTeardown, 1);

  final throwing =
      SyncBenchmark.from('throws', () => throw StateError('x'), teardown: () {
    teardowns++;
  });
  final threw = await _thrown(() => throwing.measure(opts));
  check('a throwing benchmark tears down', [threw, teardowns], [true, 2]);

  // measureRate and measureDiff print one line per benchmark.
  check('measureRate logs',
      await _logged(() => sync.measureRate(options: opts)), 1);
  check(
      'measureDiff logs one line per benchmark',
      await _logged(() async {
        await sync.measureDiff([async], options: opts);
      }),
      2);

  // A one-group table: a skipped row gets no cell, the others are measured.
  Future<List<Measurement?>> cells(List<Benchmark> rows) async => [
        for (final row in (await runComparison(
          columns: ['c'],
          groups: {'g': (_) => rows},
          metric: Metric.rate,
          options: opts,
          verify: true,
          out: StringBuffer(),
        ))
            .groups
            .single
            .rows)
          row.cells.single,
      ];
  final measured = await cells(
      [sync, const SkippedBenchmark('skipped', 'not today'), async]);
  check('a skipped row has no cell', measured[1], null);
  checkThat('the other rows are measured',
      measured[0] != null && measured[2] != null);

  check(
      'SkippedBenchmark.measure throws',
      await _thrown(() => const SkippedBenchmark('s', 'why').measure(opts)),
      true);
  check('SkippedBenchmark.reason', const SkippedBenchmark('s', 'why').reason,
      'why');

  // verify compares results and throws on a mismatch.
  check('verify throws on mismatch',
      await _thrown(() => cells([sync, const _Computed(2)])), true);
  // The error names both rows and carries both results, for a log.
  try {
    await cells([sync, const _Computed(2)]);
    checkThat('OutputMismatchError thrown', false);
  } on OutputMismatchError catch (e) {
    check('OutputMismatchError names', [e.baselineName, e.name],
        [sync.name, 'computed']);
    checkThat('OutputMismatchError results differ', e.expected != e.actual,
        [e.expected, e.actual]);
  }
  check('equal results verify', (await cells([sync, _MySync(size)])).length, 2);

  // A closure that returns a Future is awaited on every run, and verified
  // by its value.
  final mixed = await cells([
    AsyncBenchmark.from('later', () => sumLater(_data), size: size),
    SyncBenchmark.from('now', () => sumLoop(_data), size: size),
  ]);
  check('a future-returning closure is measured',
      mixed.where((m) => m != null).length, 2);
}

class _MySync extends SyncBenchmark {
  _MySync(int size) : super('sync class', size);

  @override
  Object? run() => sumLoop(_data);
}

class _MyAsync extends AsyncBenchmark {
  _MyAsync(int size) : super('async class', size);

  @override
  Future<Object?> run() async => sumLoop(_data);
}

/// Returns a result that depends on [n], so verify can tell two apart.
class _Computed extends SyncBenchmark {
  const _Computed(this.n) : super('computed');

  final int n;

  @override
  Object? run() => n == 1 ? sumLoop(_data) : sumLoop(_data) + 1;
}

/// Whether [body] throws.
Future<bool> _thrown(Future<void> Function() body) async {
  try {
    await body();
  } catch (_) {
    return true;
  }
  return false;
}

/// How many lines [body] printed; the test's own output is left alone
/// because the package logs with `print`, which a zone can intercept.
Future<int> _logged(Future<void> Function() body) async {
  var count = 0;
  await runZoned(body, zoneSpecification: ZoneSpecification(
    print: (self, parent, zone, line) {
      count++;
      parent.print(zone, line);
    },
  ));
  return count;
}
