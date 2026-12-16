import 'package:microbench/microbench.dart';

import 'common.dart';

// A user-defined renderer on the open Renderer class, and the built-in
// renderers' parts: header, one suite at a time, then footer, the way a
// renderer streams a table while it is measured.

Future<void> extending() async {
  section('Extending: renderers');
  final table = await compareTable(
    columns: ['Rate'],
    suites: {
      'sum': (_) => [
            SyncBenchmark.from('loop', () => _sum(100)),
            SyncBenchmark.from('formula', () => 99 * 100 ~/ 2),
          ],
    },
    metric: Metric.rate,
    options: opts,
    out: StringBuffer(),
  );

  // Each renderer's parts, joined, are its whole render.
  for (final renderer in <Renderer>[
    const TextRenderer(separator: ' | '),
    const RichRenderer(),
    const MarkdownRenderer(),
    const HtmlRenderer(),
    const JsonRenderer(),
    const CsvRenderer(),
    const GoBenchRenderer(),
    const TsvRenderer(),
  ]) {
    final parts = StringBuffer(renderer.header(table));
    for (final g in table.suites) {
      parts.write(renderer.suite(table, g));
    }
    parts.write(renderer.footer(table));
    check('${renderer.runtimeType}: header + suites + footer == render',
        parts.toString(), renderer.render(table));
  }
  check('TextRenderer.separator',
      const TextRenderer(separator: ' | ').separator, ' | ');

  // After the last table, microbench writes the renderer's trailer: where the
  // benchmarks ran, in Markdown and HTML unless showEnvironment is false.
  check('MarkdownRenderer.trailer', const MarkdownRenderer().trailer('here'),
      '> Measured on here\n');
  check('HtmlRenderer.trailer', const HtmlRenderer().trailer('here'),
      '> Measured on here\n');
  check('MarkdownRenderer.showEnvironment',
      const MarkdownRenderer(showEnvironment: false).showEnvironment, false);
  check('HtmlRenderer.showEnvironment: false',
      const HtmlRenderer(showEnvironment: false).trailer('here'), '');
  check('a user renderer writes no trailer',
      const TsvRenderer().trailer('here'), '');
  // Before the trailer, the notes of the run's tables, each once.
  check('MarkdownRenderer.notes', const MarkdownRenderer().notes(['n']),
      '> **Note:** n\n\n');
  check('HtmlRenderer.notes', const HtmlRenderer().notes(['n']),
      '> **Note:** n\n\n');
  check('TextRenderer.notes', const TextRenderer().notes(['n']), 'Note: n\n\n');
  check('RichRenderer.notes', const RichRenderer(color: false).notes(['n']),
      'Note: n\n\n');
  check('RichRenderer.showWarnings: false',
      const RichRenderer(showWarnings: false).notes(['n']), '');
  final Renderer plain = const TsvRenderer();
  check('Renderer.notes: a user renderer writes none', plain.notes(['n']), '');

  // A user renderer works wherever the built-in ones do.
  final out = StringBuffer();
  await compareTable(
    columns: ['Rate'],
    suites: {
      'tsv': (_) => [SyncBenchmark.from('a', () => _sum(10))],
    },
    metric: Metric.rate,
    options: opts,
    out: out,
    renderer: const TsvRenderer(),
  );
  check('TsvRenderer output', out.toString().split('\n').first,
      'suite\tvariant\t${table.columns.single}');

  // The built-in formats for other tools, of a table with known times:
  // 2 and 4 µs for 64 bytes are 32 and 16 MB/s, and a 1.5 µs row scores
  // twice the 3 µs baseline.
  final known = Comparison(
    title: 'T',
    columns: ['size=64'],
    environment: const {'os': 'linux', 'peakRss': '1'},
    suites: [
      ComparisonSuite('hex codec', [
        ComparisonRow('encode', [
          Measurement.fromSamples([2, 4], size: 64, statistic: Statistic.mean)
        ]),
        ComparisonRow('decode, fast', [
          Measurement.fromSamples([1, 2], size: 64, statistic: Statistic.mean)
        ]),
      ]),
    ],
  );
  check('CsvRenderer: one line per cell, in base units',
      const CsvRenderer().render(known).split('\n'), [
    'title,suite,row,column,ns_per_run,margin_pct,size,ratio,samples,runs,'
        'outliers',
    'T,hex codec,encode,size=64,3000,,64,,2,2,0',
    'T,hex codec,"decode, fast",size=64,1500,,64,2,2,2,0',
    '',
  ]);
  check('GoBenchRenderer: one line per sample, for benchstat',
      const GoBenchRenderer().render(known).split('\n'), [
    'os: linux',
    'peak-rss: 1',
    'Unit MB/s better=higher',
    '',
    'statistic: mean',
    'BenchmarkT/hex_codec/encode/size=64 1 2000 ns/op 32 MB/s',
    'BenchmarkT/hex_codec/encode/size=64 1 4000 ns/op 16 MB/s',
    'BenchmarkT/hex_codec/decode,_fast/size=64 1 1000 ns/op 64 MB/s',
    'BenchmarkT/hex_codec/decode,_fast/size=64 1 2000 ns/op 32 MB/s',
    '',
  ]);

  // The terminal table: a rounded box, the best cell starred, the others
  // with how many times slower they are. Without color it has no escape
  // codes; the default output picks it with color on a terminal that
  // supports it.
  check(
      'RichRenderer: a box per suite',
      const RichRenderer(color: false).render(known).split('\n').sublist(0, 7),
      [
        'T',
        '╭──────────────┬────────────────╮',
        '│ hex codec    │ size=64        │',
        '├──────────────┼────────────────┤',
        '│ encode       │ 21.3 MB/s  ↓2× │',
        '│ decode, fast │ 42.7 MB/s    ★ │',
        '╰──────────────┴────────────────╯',
      ]);
  final hex = known.suites.single;
  checkThat('RichRenderer.color: escape codes',
      const RichRenderer().suite(known, hex).contains('\x1b[1;32m★'), true);
  check('RichRenderer.color', const RichRenderer(color: false).color, false);
  // A table wider than the terminal falls back to the plain layout.
  check('RichRenderer.width', const RichRenderer(width: 33).suite(known, hex),
      const TextRenderer().suite(known, hex));
  check('RichRenderer.margins', const RichRenderer(margins: false).margins,
      false);
}

/// Tab-separated values: one line per row, the score of each column.
class TsvRenderer extends Renderer {
  const TsvRenderer();

  @override
  String header(Comparison table) =>
      'suite\tvariant\t${table.columns.join('\t')}\n';

  @override
  String suite(Comparison table, ComparisonSuite suite) => [
        for (final row in suite.rows)
          '${suite.name}\t${row.name}\t'
              '${row.cells.map((m) => m?.runtimeMicros ?? '').join('\t')}\n',
      ].join();

  @override
  String footer(Comparison table) => '';
}

int _sum(int n) {
  var s = 0;
  for (var i = 0; i < n; i++) {
    s += i;
  }
  return s;
}
