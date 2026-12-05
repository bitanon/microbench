import 'package:microbench/suite.dart';

import 'common.dart';

/// Declarations with `group` and `benchmark`, run by `runSuite(args, body)`.
/// A plain `main()` without it is covered by `web.dart` on the web and by
/// the runner's child process on the VM.
Future<void> suites() async {
  section('Declarative suites');
  group('Outer', () {
    group('Inner', () {
      benchmark('a', () => 1);
    });
    benchmark('b', () async => 2);
  });
  benchmark('c', () => 3, size: 10);

  // runRegistered measures everything declared since it last ran, with one
  // row per benchmark and the nested group names joined.
  final table = await runRegistered();
  checkThat('runRegistered returns a table', table != null);
  if (table != null) {
    check('runRegistered groups', table.groups.map((g) => g.name).toList(),
        ['Outer Inner', 'Outer', 'Benchmarks']);
    check('runRegistered rows', [
      for (final g in table.groups)
        for (final r in g.rows) r.name
    ], [
      'a',
      'b',
      'c'
    ]);
  }
  check('runRegistered empty after', await runRegistered(), null);

  // runSuite reads options from its arguments and settings from the zone.
  final out = StringBuffer();
  await BenchmarkSettings(out: out, options: opts).apply(
    () => runSuite(const [r'--filter=^Suite / two$'], () {
      group('Suite', () {
        benchmark('one', () => 1);
        benchmark('two', () => 2);
      });
    }),
  );
  check('runSuite filter', out.toString().contains('one'), false);
  check('runSuite kept row', out.toString().contains('two'), true);
}
