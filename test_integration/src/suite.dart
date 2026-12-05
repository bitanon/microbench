import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

/// Declarations with `group` and `benchmark`, run by `runMain(args, body)`.
/// A plain `main()` without it is covered by `web.dart` on the web and by
/// the runner's child process on the VM.
Future<void> suites() async {
  section('Declarative suites');

  // runMain measures what its body declared once the body returns: nested
  // group names join, a row over several columns pivots into one table,
  // and the options come from its arguments.
  final tables = <Comparison>[];
  final out = StringBuffer();
  await BenchmarkSettings(
    out: out,
    options: opts,
    onComparison: tables.add,
  ).apply(
    () => runMain(const [r'--filter=^(Outer|Sizes) '], () {
      group('Outer', () {
        group('Inner', () {
          benchmark('a', () => 1);
        });
        benchmark('b', () async => 2);
      });
      group('Sizes', () {
        for (final n in [1, 2]) {
          benchmark('fill', column: '$n', () => List.filled(n, 0));
          benchmark('generate', column: '$n', () => List.generate(n, (i) => 0));
        }
      });
      group('Dropped', () {
        benchmark('c', () => 3);
      });
    }),
  );
  check('tables by shape', tables.length, 2);
  check('runMain groups', [
    for (final t in tables)
      for (final g in t.groups) g.name
  ], [
    'Outer Inner',
    'Outer',
    'Sizes',
  ]);
  check('columns of a row', tables.last.columns, ['1', '2']);
  check('filter dropped a group', out.toString().contains('Dropped'), false);
}
