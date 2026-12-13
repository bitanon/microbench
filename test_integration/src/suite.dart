import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

/// Declarations with `suite` and `benchmark`, run by `microbench(args, body)`.
/// A plain `main()` without it is covered by `web.dart` on the web and by
/// the runner's child process on the VM.
Future<void> suites() async {
  section('Declarative suites');

  // microbench measures what its body declared once the body returns: nested
  // suite names join, a row over several columns pivots into one table,
  // and the options come from its arguments.
  final tables = <Comparison>[];
  final out = StringBuffer();
  await RunSettings(
    out: out,
    options: opts,
    onComparison: tables.add,
  ).apply(
    () => microbench(const [r'--filter=^(Outer|Sizes) '], () {
      suite('Outer', () {
        suite('Inner', () {
          benchmark('a', () => 1);
        });
        benchmark('b', () async => 2);
      });
      suite('Sizes', () {
        for (final n in [1, 2]) {
          benchmark('fill', column: '$n', () => List.filled(n, 0));
          benchmark('generate', column: '$n', () => List.generate(n, (i) => 0));
        }
      });
      suite('Dropped', () {
        benchmark('c', () => 3);
      });
    }),
  );
  check('tables by shape', tables.length, 2);
  check('microbench suites', [
    for (final t in tables)
      for (final g in t.suites) g.name
  ], [
    'Outer Inner',
    'Outer',
    'Sizes',
  ]);
  check('columns of a row', tables.last.columns, ['1', '2']);
  check('filter dropped a suite', out.toString().contains('Dropped'), false);

  // Suite hooks: setupAll once, setup and teardown around each benchmark,
  // teardownAll after the last; consume keeps results a loop makes.
  final log = <String>[];
  List<int>? list;
  await RunSettings(out: StringBuffer(), options: opts).apply(
    () => microbench(const [], () {
      setupAll(() => log.add('setupAll'));
      teardownAll(() async => log.add('teardownAll'));
      suite('Hooked', () {
        setup(() => list = List.generate(1000, (i) => i));
        teardown(() => list = null);
        benchmark('forEach', () => list!.forEach(consume));
        benchmark('for-in', () {
          for (final i in list!) {
            consume(i);
          }
          return null;
        });
      });
    }),
  );
  check('hooks ran once each', log, ['setupAll', 'teardownAll']);
  check('teardown ran', list, null);
}
