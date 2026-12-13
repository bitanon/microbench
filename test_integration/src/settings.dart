import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

/// `BenchmarkSettings` supplies the arguments that the table APIs leave out,
/// filters rows, and receives finished tables. This is what `runMain` builds
/// from the command line, but created directly.
Future<void> settings() async {
  section('Settings');
  final out = StringBuffer();
  final tables = <Comparison>[];

  final sync = SyncBenchmark.from('kept', () => 1);
  const markdown = MarkdownTableRenderer(headingLevel: 0);

  await BenchmarkSettings(
    options: opts,
    renderer: markdown,
    out: out,
    verify: true,
    onComparison: tables.add,
  ).apply(() async {
    // No options, out or renderer given: all come from the settings.
    final table = await runComparison(
      columns: ['Rate'],
      groups: {
        'from settings': (_) => [
              SyncBenchmark.from('kept', () => 1),
              SyncBenchmark.from('kept too', () => 1),
            ],
      },
      metric: Metric.rate,
    );
    check('settings table measured', table.groups.single.rows.length, 2);
  });
  check('settings out was written', out.toString().contains('| kept |'), true);
  check('settings onComparison ran', tables.length, 1);
  check('renderer renders a finished table',
      markdown.render(tables.single).contains('kept'), true);

  // A filter drops rows by "title / group / row"; a filtered-out baseline
  // hides the ratios rather than showing the wrong one.
  final filtered = StringBuffer();
  await BenchmarkSettings(
    options: opts,
    filter: RegExp('keep'),
    out: filtered,
  ).apply(() async {
    final table = await runComparison(
      columns: ['size'],
      groups: {
        'G': (c) => [
              sync,
              SyncBenchmark.from('drop', () => 2),
              SyncBenchmark.from('keep this', () => 3),
            ],
      },
      metric: Metric.rate,
    );
    check('filter kept rows',
        table.groups.single.rows.map((r) => r.name).toList(), ['keep this']);
    check('filtered table has one row', table.groups.single.rows.length, 1);
  });
  check('filter output only has the kept row',
      filtered.toString().contains('drop'), false);
  check('settings.includes',
      BenchmarkSettings(filter: RegExp('^g')).includes(null, 'g', 'r'), true);
  check('settings.includes title',
      BenchmarkSettings(filter: RegExp('t / g')).includes('t', 'g', 'r'), true);

  // apply returns the body's value and nests.
  final value = await const BenchmarkSettings(options: opts)
      .apply(() async => await Future<int>.value(7));
  check('apply returns the value', value, 7);
  final outer = BenchmarkSettings(verify: true);
  final inner = BenchmarkSettings(filter: RegExp('x'));
  final nested = outer.apply(() {
    return inner.apply(() {
      return [
        BenchmarkSettings.current.filter?.pattern,
        BenchmarkSettings.current.verify,
      ];
    });
  });
  check('inner settings win', nested, ['x', false]);

  // current without apply is the default: no options, out or renderer.
  check('default settings', [
    BenchmarkSettings.current.options,
    BenchmarkSettings.current.filter,
    BenchmarkSettings.current.verify,
  ], [
    null,
    null,
    false
  ]);
}
