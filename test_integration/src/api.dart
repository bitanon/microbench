import 'package:microbench/microbench.dart';

import 'common.dart';

// The values a table is built from: formats, metrics, measurements, options,
// statistics and the small helpers. These are pure, so with the VM and the
// web compilers agreeing on the expected values, the exact checks below are
// what the README examples show.

void formats() {
  section('Formats');
  // The dartdoc examples of the formatters.
  check('formatSize(1536)', formatSize(1536), '1.5 KiB');
  check('formatSize(0)', formatSize(0), '0 B');
  check('formatSize(1023)', formatSize(1023), '1023 B');
  check('formatCount(1234567)', formatCount(1234567), '1.23M');
  check('formatCount(999)', formatCount(999), '999');
  check('formatCount with a unit', formatCount(8570, 'ops/s'), '8.57 kops/s');
  // 125000 bytes per second in each unit; 125000 / 1024 = 122.07.
  check('formatByteRate(125000)', formatByteRate(125000), '125 kB/s');
  check('formatByteRate si', formatByteRate(125000, ByteUnits.si), '125 kB/s');
  check(
      'formatByteRate iec', formatByteRate(125000, ByteUnits.iec), '122 KiB/s');
  check('formatByteRate bits', formatByteRate(125000, ByteUnits.bits),
      '1 Mbit/s');
  check('ByteUnits', [for (final u in ByteUnits.values) u.name],
      ['si', 'iec', 'bits']);
  check('formatDuration(1)', formatDuration(1), '1 µs');
  check('formatDuration(1500)', formatDuration(1500), '1.5 ms');
  check('formatDuration(0.5)', formatDuration(0.5), '500 ns');
  check('formatDuration(2e6)', formatDuration(2e6), '2 s');
  check('formatDuration in a unit', [
    formatDuration(1500, TimeUnit.auto),
    formatDuration(1.5, TimeUnit.ns),
    formatDuration(1500, TimeUnit.us),
    formatDuration(1500, TimeUnit.ms),
    formatDuration(1500, TimeUnit.s),
  ], [
    '1.5 ms',
    '1500 ns',
    '1500 µs',
    '1.5 ms',
    '0.0015 s',
  ]);
  check('formatDecimal(1.50)', formatDecimal(1.50), '1.5');
  check('formatDecimal(2.0)', formatDecimal(2.0), '2');
  check('formatDecimal(0.333, 3)', formatDecimal(0.333, 3), '0.333');
}

void metrics() {
  section('Metrics');
  final m = Measurement.fromSamples(const [1000, 1000, 1000], size: 1000);
  // 1000 us per run: 1000 runs/s, 1000 units * 1000 = 1,000,000 units/s.
  check('rate', m.runsPerSecond, 1000);
  check('speed', m.throughput, 1000000);
  check('runtimeMillis', m.runtimeMillis, 1);
  check('runtimeSeconds', m.runtimeSeconds, 0.001);
  check('toString', m.toString(), '1 ms/run (3 runs, 3 samples)');

  check('Metric.rate name', Metric.rate.name, 'Rate');
  check('Metric.rate format', Metric.rate.format(m), '1 kops/s');
  check('Metric.runtime format', Metric.runtime.format(m), '1 ms');
  check('Metric.throughput format', Metric.throughput.format(m), '1 MB/s');
  // 1e6 bytes per second is 976.56 KiB/s, rounded.
  check('Metric.inUnits', [
    Metric.throughput.inUnits(bytes: ByteUnits.bits).format(m),
    Metric.throughput.inUnits(bytes: ByteUnits.iec).format(m),
    Metric.runtime.inUnits(time: TimeUnit.us).format(m),
    Metric.throughput.inUnits(bytes: ByteUnits.bits).name,
  ], [
    '8 Mbit/s',
    '977 KiB/s',
    '1000 µs',
    'Throughput',
  ]);
  final perSecond = Metric.perSecond('items');
  check('Metric.perSecond name', perSecond.name, 'items/s');
  check('Metric.perSecond format', perSecond.format(m), '1 Mitems/s');
  // 1000 us per run over 1000 items: 1 us per item.
  final perItem = Metric.timePer('item');
  check('Metric.timePer name', perItem.name, 'Time per item');
  check('Metric.timePer format', perItem.format(m), '1 µs/item');
  check('Metric.timePer in ns', perItem.inUnits(time: TimeUnit.ns).format(m),
      '1000 ns/item');
  check('Metric.byName Time per item', Metric.byName('Time per item')?.name,
      'Time per item');
  check('Metric.byName throughput', Metric.byName('Throughput'),
      Metric.throughput);
  check('Metric.byName items/s', Metric.byName('items/s')?.name, 'items/s');
  check('Metric.byName unknown', Metric.byName('parsecs'), null);
  final custom = Metric(
    name: 'Weighted',
    score: (x) => x.runtimeMicros,
    format: (x) => '${x.samples} samples',
  );
  check('custom metric', [custom.name, custom.score(m), custom.format(m)],
      ['Weighted', 1000.0, '3 samples']);
}

void measurementsAndStats() {
  section('Measurements and statistics');
  check(
      'Measurement.fromSamples empty throws',
      _throws(
        () => Measurement.fromSamples(const []),
      ),
      true);
  final m = Measurement.fromSamples(const [1.0, 2, 3, 4, 9], size: 5);
  // The default is the trimmed mean: 10% of five samples rounds down to
  // none dropped, so it is the mean of all five.
  check('trimmed mean', m.runtimeMicros, 3.8);
  check('statistic', m.statistic, Statistic.trimmedMean);
  check('best/worst', [m.bestMicros, m.worstMicros], [1.0, 9.0]);
  check('runs/samples', [m.runs, m.samples], [5, 5]);
  check('size', m.size, 5);
  check('sampleMicros sorted', m.sampleMicros, [1.0, 2.0, 3.0, 4.0, 9.0]);
  // Mean 3.8; deviations from the median 3 are [0, 1, 1, 2, 6], median 1.
  check('mean and deviation', [m.meanMicros, m.deviationMicros], [3.8, 1.0]);

  final ten = [for (var i = 1; i <= 9; i++) i.toDouble(), 100.0];
  check(
      'trimmed mean drops the slowest 10%',
      Measurement.fromSamples(ten, statistic: Statistic.trimmedMean)
          .runtimeMicros,
      5.0);
  check('p10, median, mean', [
    for (final s in [Statistic.p10, Statistic.median, Statistic.mean])
      Measurement.fromSamples(ten, statistic: s).runtimeMicros
  ], [
    2.0,
    5.5,
    14.5
  ]);
  // Tukey's fences around the middle half of ten, 3.25 to 7.75, reach
  // 14.5: the sample of 100 lies beyond. Counted for information only.
  check('Measurement.outliers', Measurement.fromSamples(ten).outliers, 1);
  checkThat('toString counts the outliers',
      Measurement.fromSamples(ten).toString().endsWith(', 1 outlier)'));
  check('Statistic.byLabel', Statistic.byLabel('trimmed-mean'),
      Statistic.trimmedMean);
  // One process: no margin. Two: from an independent Python copy of the
  // seeded two-level bootstrap.
  check('marginMicros of one process', m.marginMicros, 0.0);
  final twoProcesses = Measurement.pooled([
    Measurement.fromSamples(const [1.0, 2, 3], roundSizes: [2, 1]),
    Measurement.fromSamples(const [4.0, 9], roundSizes: [1, 1]),
  ]);
  check('marginMicros of two processes (95% bootstrap)',
      twoProcesses.marginMicros, 3.017857142857143);
  check('relativeMargin', twoProcesses.relativeMargin, 3.017857142857143 / 3.8);
  check('processes', [
    twoProcesses.processes,
    twoProcesses.processRounds
  ], [
    2,
    [2, 2]
  ]);
  final pooled = Measurement.pooled([
    Measurement.fromSamples(const [1.0, 2], runs: 20),
    Measurement.fromSamples(const [3.0, 4], runs: 20),
  ]);
  check('Measurement.pooled', [
    pooled.sampleMicros,
    pooled.runs
  ], [
    [1.0, 2.0, 3.0, 4.0],
    40
  ]);
  // A table built by hand, as a tool that reads results from elsewhere does.
  final byHand = Comparison(
    columns: ['c'],
    title: 'T',
    suites: [
      ComparisonSuite('g', [
        ComparisonRow('r', [
          Measurement.fromSamples(const [1.0, 2])
        ]),
      ]),
    ],
  );
  check('a table built by hand',
      byHand.suites.single.rows.single.cells.single!.sampleMicros, [1.0, 2.0]);
  check(
      'MeasureOptions.copyWith(batchTarget:)',
      MeasureOptions.standard
          .copyWith(batchTarget: const Duration(milliseconds: 200))
          .batchTarget,
      const Duration(milliseconds: 200));
  check(
      'MeasureOptions.copyWith(statistic:)',
      MeasureOptions.standard.copyWith(statistic: Statistic.median).statistic,
      Statistic.median);

  final summarized = const Measurement(
    runtimeMicros: 100,
    bestMicros: 90,
    worstMicros: 120,
    deviationMicros: 5,
    runs: 30,
    samples: 3,
    size: 400,
  );
  check(
      'summarized deviations',
      [summarized.relativeDeviation, summarized.cv, summarized.stdDevMicros],
      [0.05, 0, 0]);
  final restored = Measurement.fromJson(summarized.toJson());
  check('measurement JSON', restored.toJson(), summarized.toJson());

  // formatRatio is the one-line helper the CLI prints.
  check('formatRatio faster', formatRatio(2, 1), '2x faster');
  check('formatRatio slower', formatRatio(1, 2, ' (', ')'), ' (2x slower)');
  check('formatRatio same', formatRatio(1, 1), '1x faster');
}

void options() {
  section('Options');
  const o = MeasureOptions.standard;
  final copy = o.copyWith(warmup: const Duration(seconds: 3), rounds: 7);
  check('copyWith', [
    copy.warmup,
    copy.rounds,
    copy.duration
  ], [
    const Duration(seconds: 3),
    7,
    o.duration,
  ]);
  check('copyWith keeps defaults', o.copyWith().rounds, o.rounds);
  check('copyWith samples and batch',
      o.copyWith(samples: 9, batchTarget: Duration.zero).samples, 9);
  check('presets grow', [
    MeasureOptions.quick.samples < o.samples,
    o.samples < MeasureOptions.full.samples,
  ], [
    true,
    true
  ]);
  check('standard rounds', o.rounds, 4);
}

bool _throws(void Function() body) {
  try {
    body();
  } catch (_) {
    return true;
  }
  return false;
}

void valueHelpers() {
  section('Value helpers');
  check('formatSize', formatSize(1 << 20), '1 MiB');
}

void rendererStyles() {
  section('Renderer styles');
  final style = CellStyle.html;
  check('CellStyle.html', [style.bestMark, style.fasterMark],
      ['&#127775;', '&#128314;']);
  final custom = CellStyle(barWidth: 0, ratios: false, margins: false);
  check('CellStyle custom', [custom.barWidth, custom.ratios, custom.margins],
      [0, false, false]);
  final cell = ComparisonCell(
    measurement: Measurement.fromSamples(const [1, 1, 1]),
    score: 1,
    best: 1,
    isBaseline: false,
    ratio: 0.5,
  );
  // A barWidth of 0 hides the bar; otherwise it fills the whole width for
  // the best cell.
  check('CellStyle.bar width 0', custom.bar(cell), '');
  check('CellStyle.bar width', const CellStyle(barWidth: 4).bar(cell), '████');
  // Ratios off leaves only the best mark on a best cell.
  final marked = CellStyle(ratios: false);
  check('CellStyle.marks with ratios off', marked.marks(cell), '🌟');
  check(
      'CellStyle.marks empty',
      const CellStyle(ratios: false).marks(const ComparisonCell(
          measurement: null,
          score: 0,
          best: 1,
          isBaseline: false,
          ratio: null)),
      '');
  check('cell getters', [cell.isSkipped, cell.isBest], [false, true]);
  check('ComparisonCell.fraction', cell.fraction, 1.0);
  check('ComparisonCell.isSimilar', cell.isSimilar, false);

  // Plain-text bars and marks, for a terminal without emoji.
  const ascii = CellStyle(
      barWidth: 4,
      barFilled: '#',
      barEmpty: '.',
      bestMark: '*',
      fasterMark: '+',
      slowerMark: '-',
      ratios: false);
  check(
      'CellStyle ascii marks',
      [ascii.barFilled, ascii.barEmpty, ascii.fasterMark, ascii.slowerMark],
      ['#', '.', '+', '-']);
  final half = ComparisonCell(
    measurement: Measurement.fromSamples(const [2, 2, 2]),
    score: 1,
    best: 2,
    isBaseline: false,
    ratio: 0.5,
  );
  check('ComparisonCell.fraction (half)', half.fraction, 0.5);
  check('CellStyle.bar ascii', ascii.bar(half), '##..');
}
