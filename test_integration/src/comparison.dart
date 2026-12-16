import 'dart:convert';

import 'package:microbench/microbench.dart';

import 'common.dart';

// The table APIs: compareTable, its renderers, the JSON round trip, and
// BenchmarkDiff.

int _sum(List<int> data) {
  var sum = 0;
  for (final x in data) {
    sum += x;
  }
  return sum;
}

/// A one-suite table of [rows] in runs per second, like a quick comparison
/// in a user's program; quiet unless [out] is given.
Future<Comparison> _quick(String suite, Map<String, Object? Function()> rows,
        {StringSink? out, Renderer? renderer}) =>
    compareTable(
      columns: ['Rate'],
      suites: {
        suite: (_) => [
              for (final MapEntry(:key, :value) in rows.entries)
                SyncBenchmark.from(key, value),
            ],
      },
      metric: Metric.rate,
      options: opts,
      out: out ?? StringBuffer(),
      renderer: renderer,
    );

final _inputs = [
  for (final n in [16, 1024]) List<int>.generate(n, (i) => i),
];

Future<void> comparisons() async {
  section('Comparisons');
  // README: the join comparison from the Guides table.
  final parts = List<String>.filled(1000, 'word');
  final table = await _quick('join', {
    'join': () => parts.join(),
    'StringBuffer': () => (StringBuffer()..writeAll(parts)).toString(),
  });
  check('table title', table.title, null);
  check('table suite', table.suites.single.name, 'join');
  check('table metric', table.metric.name, 'Rate');
  check('table rows', table.suites.single.rows.map((r) => r.name).toList(),
      ['join', 'StringBuffer']);
  check('table measured every cell',
      table.suites.single.rows.every((r) => r.cells.single != null), true);
  check(
      'table baseline', table.cell(table.suites.single, 0, 0).isBaseline, true);

  // Throughput is the default metric; it needs a size per run.
  final input = _inputs.last;
  final sized = await compareTable(
    columns: ['Throughput'],
    suites: {
      'sum': (_) => [
            SyncBenchmark.from('loop', () => _sum(input), size: input.length),
            SyncBenchmark.from(
                'fold', () => input.fold<int>(0, (a, b) => a + b),
                size: input.length),
          ],
    },
    options: opts,
    out: StringBuffer(),
  );
  check('default metric', sized.metric.name, 'Throughput');
  check('Comparison headers', [sized.suiteHeader, sized.rowHeader],
      ['Benchmark', 'Variant']);
  show('Comparison.warnings', sized.warnings);
  // Notes say how a run differs from a release build, and never fail it.
  show('Comparison.notes', sized.notes);
  final debug = Comparison(
      columns: const [],
      environment: const {'runtime': 'jit', 'asserts': 'on'});
  check(
      'Comparison.notes of a debug build',
      [for (final n in debug.notes) n.split(',').first],
      ['Ran on the JIT', 'Ran with asserts on']);

  final explicit = await compareTable(
    columns: ['Runtime'],
    suites: {
      'explicit': (_) => [SyncBenchmark.from('loop', () => _sum(input))],
    },
    metric: Metric.runtime,
    alpha: null,
    options: opts,
    out: StringBuffer(),
    renderer: const MarkdownRenderer(headingLevel: 0, showWarnings: false),
  );
  check('explicit metric', explicit.metric, Metric.runtime);
  check('alpha null', explicit.alpha, null);

  // verify compares outputs; this one must throw.
  check(
      'verify throws',
      await _thrown(() => compareTable(
            columns: ['Rate'],
            suites: {
              'mismatch': (_) => [
                    SyncBenchmark.from('a', () => 1),
                    SyncBenchmark.from('b', () => 2),
                  ],
            },
            metric: Metric.rate,
            options: opts,
            verify: true,
            out: StringBuffer(),
          )),
      true);

  // compareTable: several suites, several columns, one skipped cell.
  final suites = await compareTable(
    columns: ['16B', '1KB'],
    suites: {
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
  check('compareTable suites', suites.suites.map((g) => g.name).toList(),
      ['Sum', 'Only small']);
  check('compareTable skipped cell', suites.suites[1].rows[1].cells[0], null);
  // Which row wins depends on the platform; one of them must.
  check('compareTable best',
      [0, 1].any((r) => suites.cell(suites.suites[0], r, 0).isBest), true);
  // fold has a ratio to the baseline loop in both suites: in three cells,
  // as one is skipped. Markdown and HTML show it.
  final geomeans = suites.geomeans;
  check('Comparison.geomeans',
      [for (final g in geomeans) '${g.row} ${g.cells}'], ['fold 3']);
  checkThat('Comparison.geomeans ratio', geomeans.single.ratio > 0,
      geomeans.single.ratio);
  checkThat(
      'the Markdown footer shows the geomean',
      const MarkdownRenderer()
          .footer(suites)
          .startsWith('\n> **Geomean vs baseline:** fold '),
      const MarkdownRenderer().footer(suites));
  // The text footer ranks both rows by their slowdowns against the best of
  // each column.
  checkThat(
      'the text footer shows the geomeans',
      const TextRenderer()
          .footer(suites)
          .startsWith(RegExp(r'Geomean: loop .+ · fold ')),
      const TextRenderer().footer(suites));

  // A progress callback sees every cell as it finishes.
  final seen = <String>[];
  await compareTable(
    columns: ['a'],
    suites: {
      'G': (c) => [SyncBenchmark.from('r', () => 1)],
    },
    options: opts,
    out: StringBuffer(),
    onMeasure: (suite, benchmark, column, result) =>
        seen.add('$suite/${benchmark.name}/$column/${result != null}'),
  );
  check('onMeasure', seen, ['G/r/0/true']);

  // A suite whose columns disagree in row count is an error.
  check(
      'compareTable row count mismatch',
      await _thrown(() => compareTable(
            columns: ['a', 'b'],
            suites: {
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
  for (final renderer in <Renderer>[
    const TextRenderer(),
    const RichRenderer(color: false),
    const MarkdownRenderer(),
    const HtmlRenderer(),
    const JsonRenderer(),
  ]) {
    final out = StringBuffer();
    await _quick('Repeat one char', {'*': () => 'x' * 100},
        out: out, renderer: renderer);
    show('${renderer.runtimeType} output', out);
    checkThat(
        '${renderer.runtimeType} writes a table', out.isNotEmpty, out.length);
  }

  // The JSON renderer writes one table per line, which parses back exactly.
  final json = StringBuffer();
  await _quick('saved', {'a': () => 1},
      out: json, renderer: const JsonRenderer());
  final restored = Comparison.parseAll(json.toString());
  check('JSON round trip', restored.single.toJson(),
      jsonDecode(json.toString().trim()));
  check('JSON suite', restored.single.suites.single.name, 'saved');
  // Indented JSON and an array of tables parse too.
  final pretty =
      const JsonEncoder.withIndent('  ').convert(restored.single.toJson());
  check('indented JSON', Comparison.parseAll(pretty).single.suites.single.name,
      'saved');
  check('JSON array', Comparison.parseAll('[$pretty]').length, 1);
  check(
      'bad JSON throws', _throws(() => Comparison.parseAll('not json')), true);

  section('Regressions');
  // "Before": the saved table. "After": the same table, doing more work.
  final saved = Comparison.parseAll(json.toString());
  final after = await _quick('saved', {'a': () => sumTwice()});
  final diff = BenchmarkDiff(saved, [after]);
  check('diff matched the cell', diff.changes.length, 1);
  check('diff label', diff.changes.single.label, 'saved / a / Rate');
  show('diff verdict', diff.changes.single.kind.name);
  show('diff p-value', diff.changes.single.pValue);
  show('diff.render()', '\n${diff.render()}');
  checkThat('diff.render mentions the label', diff.render().contains('saved'));
  // The same table in Markdown, for a pull request comment, and as JSON
  // for other tools.
  final markdown = diff.renderMarkdown();
  check('diff.renderMarkdown header', markdown.split('\n').first,
      '| Benchmark | Before | After | Change | Verdict |');
  checkThat('diff.renderMarkdown row',
      markdown.contains('| saved / a / Rate |'), markdown);
  final Map<String, Object?> diffJson = diff.toJson();
  check('diff.toJson threshold', diffJson['threshold'], 0.05);
  check('diff.toJson changes', (diffJson['changes']! as List).length, 1);
  // The geometric mean of new time over old, over the cells measured in
  // both runs: here the one cell's ratio.
  final double? geomean = diff.geomean;
  checkThat('BenchmarkDiff.geomean',
      (geomean! / diff.changes.single.ratio! - 1).abs() < 1e-9, geomean);
  check('diff.toJson geomean', diffJson['geomean'], geomean);
  // regressions and improvements are the significant changes past the
  // threshold; warnings flag runs that are not comparable.
  final List<BenchmarkChange> slower = diff.regressions;
  final List<BenchmarkChange> faster = diff.improvements;
  checkThat('diff.regressions + improvements',
      slower.length + faster.length <= 1, [slower.length, faster.length]);
  show('diff.warnings', diff.warnings);
  // Notes name the commits measured, and another microbench version.
  show('diff.notes', diff.notes);
  checkThat('diff.notes: the same microbench version',
      !diff.notes.any((n) => n.contains('microbench version')), diff.notes);
  final change = diff.changes.single;
  checkThat('BenchmarkChange.before and after',
      change.before != null && change.after != null);
  // Every measured cell records when it finished. A cell with the same time
  // in both runs was kept, as `--update` keeps the suites it does not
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
