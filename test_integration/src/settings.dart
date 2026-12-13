import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

/// `RunSettings` supplies the arguments that the table APIs leave out,
/// filters rows, and receives finished tables. This is what `microbench` builds
/// from the command line, but created directly.
Future<void> settings() async {
  section('Settings');
  final out = StringBuffer();
  final tables = <Comparison>[];

  final sync = SyncBenchmark.from('kept', () => 1);
  const markdown = MarkdownRenderer(headingLevel: 0);

  await RunSettings(
    options: opts,
    renderer: markdown,
    out: out,
    verify: true,
    onComparison: tables.add,
  ).apply(() async {
    // No options, out or renderer given: all come from the settings.
    final table = await compareTable(
      columns: ['Rate'],
      suites: {
        'from settings': (_) => [
              SyncBenchmark.from('kept', () => 1),
              SyncBenchmark.from('kept too', () => 1),
            ],
      },
      metric: Metric.rate,
    );
    check('settings table measured', table.suites.single.rows.length, 2);
  });
  check('settings out was written', out.toString().contains('| kept |'), true);
  check('settings onComparison ran', tables.length, 1);
  check('renderer renders a finished table',
      markdown.render(tables.single).contains('kept'), true);

  // A filter drops rows by "title / suite / row"; a filtered-out baseline
  // hides the ratios rather than showing the wrong one.
  final filtered = StringBuffer();
  await RunSettings(
    options: opts,
    filter: RegExp('keep'),
    out: filtered,
  ).apply(() async {
    final table = await compareTable(
      columns: ['size'],
      suites: {
        'G': (c) => [
              sync,
              SyncBenchmark.from('drop', () => 2),
              SyncBenchmark.from('keep this', () => 3),
            ],
      },
      metric: Metric.rate,
    );
    check('filter kept rows',
        table.suites.single.rows.map((r) => r.name).toList(), ['keep this']);
    check('filtered table has one row', table.suites.single.rows.length, 1);
  });
  check('filter output only has the kept row',
      filtered.toString().contains('drop'), false);
  // units and timeUnit change how tables are written, not what is saved.
  final inBits = StringBuffer();
  await RunSettings(
    options: opts,
    out: inBits,
    units: ByteUnits.bits,
    timeUnit: TimeUnit.ns,
  ).apply(() async {
    final table = await compareTable(
      columns: ['Throughput'],
      suites: {
        'G': (_) => [SyncBenchmark.from('bytes', () => 1, size: 8)]
      },
    );
    final runtime = await compareTable(
      columns: ['Runtime'],
      suites: {
        'G': (_) => [SyncBenchmark.from('time', () => 1)]
      },
      metric: Metric.runtime,
    );
    check('units keep the metric name', table.metric.name, 'Throughput');
    check('units are not saved', table.toJson()['metric'], 'Throughput');
    check('timeUnit keeps the metric name', runtime.metric.name, 'Runtime');
    // In other units, a copy: the same cells, written in MB/s.
    final si = table.inUnits(bytes: ByteUnits.si);
    check('Comparison.inUnits', [
      si.suites.single.rows.single.cells.single,
      si.metric
          .format(si.suites.single.rows.single.cells.single!)
          .endsWith('B/s'),
    ], [
      table.suites.single.rows.single.cells.single,
      true,
    ]);
    check('Comparison.inUnits time',
        runtime.inUnits(time: TimeUnit.ms).metric.name, 'Runtime');
  });
  check('units write bits', inBits.toString().contains('bit/s'), true);
  check('timeUnit writes ns', inBits.toString().contains(' ns'), true);
  final both = RunSettings(units: ByteUnits.iec, timeUnit: TimeUnit.ms);
  check('settings units', [both.units, both.timeUnit],
      [ByteUnits.iec, TimeUnit.ms]);
  check('settings.includes',
      RunSettings(filter: RegExp('^g')).includes(null, 'g', 'r'), true);
  check('settings.includes title',
      RunSettings(filter: RegExp('t / g')).includes('t', 'g', 'r'), true);

  // apply returns the body's value and nests.
  final value = await const RunSettings(options: opts)
      .apply(() async => await Future<int>.value(7));
  check('apply returns the value', value, 7);
  final outer = RunSettings(verify: true);
  final inner = RunSettings(filter: RegExp('x'));
  final nested = outer.apply(() {
    return inner.apply(() {
      return [
        RunSettings.current.filter?.pattern,
        RunSettings.current.verify,
      ];
    });
  });
  check('inner settings win', nested, ['x', false]);

  // current without apply is the default: no options, out or renderer.
  check('default settings', [
    RunSettings.current.options,
    RunSettings.current.filter,
    RunSettings.current.verify,
  ], [
    null,
    null,
    false
  ]);
}
