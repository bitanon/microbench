import 'dart:convert';

import 'package:microbench/microbench.dart';

import 'common.dart';

// The table APIs: compare, matrix and runComparison, their renderers, the
// JSON round trip, and BenchmarkDiff.

int _sum(List<int> data) {
  var sum = 0;
  for (final x in data) {
    sum += x;
  }
  return sum;
}

final _inputs = [
  for (final n in [16, 1024]) List<int>.generate(n, (i) => i),
];

Future<void> comparisons() async {
  section('Comparisons');
  // README: the join comparison from the Guides table.
  final parts = List<String>.filled(1000, 'word');
  final table = await compare(
    'join',
    {
      'join': () => parts.join(),
      'StringBuffer': () => (StringBuffer()..writeAll(parts)).toString(),
    },
    options: opts,
    out: StringBuffer(), // quiet by default
  );
  check('compare title', table.title, null);
  check('compare group', table.groups.single.name, 'join');
  check('compare metric', table.metric.name, 'Rate');
  check('compare rows', table.groups.single.rows.map((r) => r.name).toList(),
      ['join', 'StringBuffer']);
  check('compare measured every cell',
      table.groups.single.rows.every((r) => r.cells.single != null), true);
  check('compare baseline', table.cell(table.groups.single, 0, 0).isBaseline,
      true);

  final input = _inputs.last;
  final sized = await compare(
    'sum',
    {
      'loop': () => _sum(input),
      'fold': () => input.fold<int>(0, (a, b) => a + b)
    },
    size: input.length,
    options: opts,
    out: StringBuffer(),
  );
  check('compare sized metric', sized.metric.name, 'Throughput');

  final explicit = await compare(
    'explicit',
    {'loop': () => _sum(input)},
    metric: Metric.runtime,
    alpha: null,
    options: opts,
    out: StringBuffer(),
    renderer: const MarkdownTableRenderer(headingLevel: 0, showWarnings: false),
  );
  check('compare explicit metric', explicit.metric, Metric.runtime);
  check('compare alpha null', explicit.alpha, null);

  // verify compares outputs; this one must throw.
  check(
      'compare verify throws',
      await _thrown(() => compare(
            'mismatch',
            {'a': () => 1, 'b': () => 2},
            options: opts,
            verify: true,
            out: StringBuffer(),
          )),
      true);

  final m = await matrix(
    'by size',
    cases: _inputs,
    size: (data) => data.length,
    variants: {
      'loop': _sum,
      'fold': (List<int> data) => data.fold<int>(0, (a, b) => a + b)
    },
    options: opts,
    out: StringBuffer(),
  );
  check('matrix columns', m.columns, ['16B', '1KB']);
  check('Comparison headers', [m.groupHeader, m.rowHeader],
      ['Benchmark', 'Variant']);
  show('Comparison.warnings', m.warnings);
  check('matrix rows', m.groups.single.rows.length, 2);

  final labels = await matrix(
    'labelled',
    cases: _inputs,
    label: (data) => 'n=${data.length}',
    variants: {'loop': _sum},
    options: opts,
    out: StringBuffer(),
    metric: Metric.rate,
  );
  check('matrix custom label', labels.columns, ['n=16', 'n=1024']);

  // runComparison: several groups, several columns, one skipped cell.
  final groups = await runComparison(
    columns: ['16B', '1KB'],
    groups: {
      'Sum': (c) => [
            SyncBenchmark.from('loop', () => _sum(_inputs[c])),
            SyncBenchmark.from(
                'fold', () => _inputs[c].fold<int>(0, (a, b) => a + b)),
          ],
      'Only small': (c) => [
            SyncBenchmark.from('loop', () => _sum(_inputs[c])),
            c == 0
                ? const SkippedBenchmark('fold', 'too small')
                : SyncBenchmark.from(
                    'fold', () => _inputs[c].fold<int>(0, (a, b) => a + b)),
          ],
    },
    title: 'Run comparison',
    metric: Metric.rate,
    options: opts,
    out: StringBuffer(),
  );
  check('runComparison groups', groups.groups.map((g) => g.name).toList(),
      ['Sum', 'Only small']);
  check('runComparison skipped cell', groups.groups[1].rows[1].cells[0], null);
  // Which row wins depends on the platform; one of them must.
  check('runComparison best',
      [0, 1].any((r) => groups.cell(groups.groups[0], r, 0).isBest), true);

  // A progress callback sees every cell as it finishes.
  final seen = <String>[];
  await runComparison(
    columns: ['a'],
    groups: {
      'G': (c) => [SyncBenchmark.from('r', () => 1)],
    },
    options: opts,
    out: StringBuffer(),
    onMeasure: (group, benchmark, column, result) =>
        seen.add('$group/${benchmark.name}/$column/${result != null}'),
  );
  check('onMeasure', seen, ['G/r/0/true']);

  // A group whose columns disagree in row count is an error.
  check(
      'runComparison row count mismatch',
      await _thrown(() => runComparison(
            columns: ['a', 'b'],
            groups: {
              'G': (c) => [
                    for (var i = 0; i <= c; i++)
                      SyncBenchmark.from('r$i', () => i)
                  ],
            },
            options: opts,
            out: StringBuffer(),
          )),
      true);

  section('Renderers');
  for (final renderer in <TableRenderer>[
    const TextTableRenderer(),
    const MarkdownTableRenderer(),
    const HtmlTableRenderer(),
    const JsonTableRenderer(),
  ]) {
    final out = StringBuffer();
    await compare('Repeat one char', {'*': () => 'x' * 100},
        options: opts, out: out, renderer: renderer);
    show('${renderer.runtimeType} output', out);
    checkThat(
        '${renderer.runtimeType} writes a table', out.isNotEmpty, out.length);
  }

  // The JSON renderer writes one table per line, which parses back exactly.
  final json = StringBuffer();
  await compare('saved', {'a': () => 1},
      options: opts, out: json, renderer: const JsonTableRenderer());
  final restored = parseComparisons(json.toString());
  check('JSON round trip', restored.single.toJson(),
      jsonDecode(json.toString().trim()));
  check('JSON group', restored.single.groups.single.name, 'saved');
  // Indented JSON and an array of tables parse too.
  final pretty =
      const JsonEncoder.withIndent('  ').convert(restored.single.toJson());
  check('indented JSON', parseComparisons(pretty).single.groups.single.name,
      'saved');
  check('JSON array', parseComparisons('[$pretty]').length, 1);
  check('bad JSON throws', _throws(() => parseComparisons('not json')), true);

  section('Regressions');
  // "Before": the saved table. "After": the same table, doing more work.
  final saved = parseComparisons(json.toString());
  final after = await compare('saved', {'a': () => sumTwice()},
      options: opts, out: StringBuffer());
  final diff = BenchmarkDiff(saved, [after]);
  check('diff matched the cell', diff.changes.length, 1);
  check('diff label', diff.changes.single.label, 'saved / a / Rate');
  show('diff verdict', diff.changes.single.kind.name);
  show('diff p-value', diff.changes.single.pValue);
  show('diff.render()', '\n${diff.render()}');
  checkThat('diff.render mentions the label', diff.render().contains('saved'));
  // regressions and improvements are the significant changes past the
  // threshold; warnings flag runs that are not comparable.
  final List<BenchmarkChange> slower = diff.regressions;
  final List<BenchmarkChange> faster = diff.improvements;
  checkThat('diff.regressions + improvements',
      slower.length + faster.length <= 1, [slower.length, faster.length]);
  show('diff.warnings', diff.warnings);
  final change = diff.changes.single;
  checkThat('BenchmarkChange.before and after',
      change.before != null && change.after != null);
  // Every measured cell records when it finished. A cell with the same time
  // in both runs was kept, as `--update` keeps the groups it does not
  // measure again: unchanged, and only counted by render().
  checkThat('Measurement.measuredAt', change.after!.measuredAt != null);
  check('a cell measured again is not kept', change.isKept, false);
  final same = BenchmarkDiff(saved, saved);
  check('BenchmarkChange.isKept', same.changes.single.isKept, true);
  checkThat('render counts the kept cells',
      same.render().contains('1 not measured again'), same.render());

  // A cell only in one run is added or removed, not compared.
  final removed = BenchmarkDiff(saved, <Comparison>[]);
  check('diff removed', removed.changes.single.kind, ChangeKind.removed);
  final added = BenchmarkDiff(<Comparison>[], saved);
  check('diff added', added.changes.single.kind, ChangeKind.added);
  check('added has no ratio', added.changes.single.ratio, null);

  // Two cells with the same path are an error.
  check('diff rejects duplicates',
      _throws(() => BenchmarkDiff(saved, [...saved, ...saved])), true);
}

int sumTwice() => _sum(_inputs.last) * 2;

bool _throws(void Function() body) {
  try {
    body();
  } catch (_) {
    return true;
  }
  return false;
}

Future<bool> _thrown(Future<void> Function() body) async {
  try {
    await body();
  } catch (_) {
    return true;
  }
  return false;
}
