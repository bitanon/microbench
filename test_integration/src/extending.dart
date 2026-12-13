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
    const MarkdownRenderer(),
    const HtmlRenderer(),
    const JsonRenderer(),
    const CsvRenderer(),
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
      const CsvRenderer().trailer('here'), '');
  // Before the trailer, the notes of the run's tables, each once.
  check('MarkdownRenderer.notes', const MarkdownRenderer().notes(['n']),
      '> **Note:** n\n\n');
  check('HtmlRenderer.notes', const HtmlRenderer().notes(['n']),
      '> **Note:** n\n\n');
  check('TextRenderer.notes', const TextRenderer().notes(['n']), 'Note: n\n\n');
  final Renderer plain = const CsvRenderer();
  check('Renderer.notes: a user renderer writes none', plain.notes(['n']), '');

  // A user renderer works wherever the built-in ones do.
  final out = StringBuffer();
  await compareTable(
    columns: ['Rate'],
    suites: {
      'csv': (_) => [SyncBenchmark.from('a', () => _sum(10))],
    },
    metric: Metric.rate,
    options: opts,
    out: out,
    renderer: const CsvRenderer(),
  );
  check('CsvRenderer output', out.toString().split('\n').first,
      'suite,variant,${table.columns.single}');
}

/// Comma-separated values: one line per row, the score of each column.
class CsvRenderer extends Renderer {
  const CsvRenderer();

  @override
  String header(Comparison table) =>
      'suite,variant,${table.columns.join(',')}\n';

  @override
  String suite(Comparison table, ComparisonSuite suite) => [
        for (final row in suite.rows)
          '${suite.name},${row.name},'
              '${row.cells.map((m) => m?.runtimeMicros ?? '').join(',')}\n',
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
