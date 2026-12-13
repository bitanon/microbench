import 'package:microbench/microbench.dart';

import 'common.dart';

// A user-defined renderer on the open TableRenderer class, and the built-in
// renderers' parts: header, one group at a time, then footer, the way a
// renderer streams a table while it is measured.

Future<void> extending() async {
  section('Extending: renderers');
  final table = await runComparison(
    columns: ['Rate'],
    groups: {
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
  for (final renderer in <TableRenderer>[
    const TextTableRenderer(separator: ' | '),
    const MarkdownTableRenderer(),
    const HtmlTableRenderer(),
    const JsonTableRenderer(),
    const CsvRenderer(),
  ]) {
    final parts = StringBuffer(renderer.header(table));
    for (final g in table.groups) {
      parts.write(renderer.group(table, g));
    }
    parts.write(renderer.footer(table));
    check('${renderer.runtimeType}: header + groups + footer == render',
        parts.toString(), renderer.render(table));
  }
  check('TextTableRenderer.separator',
      const TextTableRenderer(separator: ' | ').separator, ' | ');

  // After the last table, runMain writes the renderer's trailer: where the
  // benchmarks ran, in Markdown and HTML unless showEnvironment is false.
  check('MarkdownTableRenderer.trailer',
      const MarkdownTableRenderer().trailer('here'), '> Measured on here\n');
  check('HtmlTableRenderer.trailer', const HtmlTableRenderer().trailer('here'),
      '> Measured on here\n');
  check(
      'MarkdownTableRenderer.showEnvironment',
      const MarkdownTableRenderer(showEnvironment: false).showEnvironment,
      false);
  check('HtmlTableRenderer.showEnvironment: false',
      const HtmlTableRenderer(showEnvironment: false).trailer('here'), '');
  check('a user renderer writes no trailer',
      const CsvRenderer().trailer('here'), '');

  // A user renderer works wherever the built-in ones do.
  final out = StringBuffer();
  await runComparison(
    columns: ['Rate'],
    groups: {
      'csv': (_) => [SyncBenchmark.from('a', () => _sum(10))],
    },
    metric: Metric.rate,
    options: opts,
    out: out,
    renderer: const CsvRenderer(),
  );
  check('CsvRenderer output', out.toString().split('\n').first,
      'group,variant,${table.columns.single}');
}

/// Comma-separated values: one line per row, the score of each column.
class CsvRenderer extends TableRenderer {
  const CsvRenderer();

  @override
  String header(Comparison table) =>
      'group,variant,${table.columns.join(',')}\n';

  @override
  String group(Comparison table, ComparisonGroup group) => [
        for (final row in group.rows)
          '${group.name},${row.name},'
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
