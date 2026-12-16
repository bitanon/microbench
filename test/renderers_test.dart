// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart';
import 'package:microbench/src/renderers.dart' show measuredOn, notesOf;
import 'package:test/test.dart';

import 'utils.dart';

/// 2 us per run over 1000 bytes (500 MB/s) with a confidence margin of
/// [margin] us.
Comparison withMargin(double margin) => Comparison(
    columns: ['c'],
    title: 'T',
    baseline: null,
    suites: [
      ComparisonSuite('g', [
        ComparisonRow('r', [
          Measurement(
            runtimeMicros: 2,
            bestMicros: 2,
            worstMicros: 2,
            deviationMicros: 0,
            runs: 1,
            samples: 1,
            size: 1000,
            marginMicros: margin,
          ),
        ]),
      ]),
    ]);

/// A and B from the same samples (10 us per run, not significantly
/// different), so B shows no ratio; C is clearly faster.
Comparison similarRows() => Comparison(
      title: 'T',
      columns: ['x'],
      alpha: 0.05,
      suites: [
        ComparisonSuite('g', [
          ComparisonRow('A', [
            sampled([10, 11, 12, 13, 14])
          ]),
          ComparisonRow('B', [
            sampled([10, 11, 12, 13, 14])
          ]),
          ComparisonRow('C', [
            sampled([1, 1.1, 1.2, 1.3, 1.4])
          ]),
        ]),
      ],
    );

/// One row of 0.5 ns per run, which warns.
Comparison warned() => oneColumn(null, {'fast': fixed(0.0005)});

void main() {
  late Comparison table;
  setUpAll(() async {
    final measured = await compareTable(
      title: 'Speed',
      columns: ['small', 'large'],
      suiteHeader: 'Algorithm',
      rowHeader: 'Library',
      suites: sampleSuites(),
    );
    // Without the timer of the machine running the tests: on node it moves
    // in steps of 1 ms, which would warn about the fixed batches below.
    table = Comparison(
      title: measured.title,
      columns: measured.columns,
      suiteHeader: measured.suiteHeader,
      rowHeader: measured.rowHeader,
      metric: measured.metric,
      baseline: measured.baseline,
      alpha: measured.alpha,
      environment: {...measured.environment}..remove('timer'),
      suites: measured.suites,
    );
  });

  Comparison untitled() => Comparison(
        columns: table.columns,
        suites: table.suites,
        suiteHeader: table.suiteHeader,
        rowHeader: table.rowHeader,
      );

  group('HtmlRenderer', () {
    test('the full table: heading, rowspans, bars, marks and ratios', () {
      expect(const HtmlRenderer().render(table), '''
### Speed

<table>
<thead>
  <tr>
    <th>Algorithm</th>
    <th>Library</th>
    <th>small</th>
    <th>large</th>
  </tr>
</thead>
<tbody>
  <tr>
    <td rowspan="3">Hash</td>
    <td>A</td>
    <td><code>████████████████</code> <br> <small><b>1 GB/s</b> &#127775;</small></td>
    <td><code>████░░░░░░░░░░░░</code> <br> <small>250 MB/s</small></td>
  </tr>
  <tr>
    <td>B</td>
    <td><code>████████░░░░░░░░</code> <br> <small>500 MB/s &#128315;2x</small></td>
    <td><code>████████████████</code> <br> <small><b>1 GB/s</b> &#128314;4x</small></td>
  </tr>
  <tr>
    <td>C</td>
    <td></td>
    <td><code>████████░░░░░░░░</code> <br> <small>500 MB/s &#128314;2x</small></td>
  </tr>
  <tr>
    <td>Solo</td>
    <td>X</td>
    <td><code>████████████████</code> <br> <small><b>1 GB/s</b> &#127775;</small></td>
    <td></td>
  </tr>
</tbody>
</table>

''');
    });

    test('no bars and no heading, with a custom best mark', () {
      const r = HtmlRenderer(
        style: CellStyle(barWidth: 0, bestMark: '*'),
        headingLevel: 0,
      );
      final html = r.render(table);
      expect(html, startsWith('<table>\n'));
      expect(html, contains('<td><small><b>1 GB/s</b> *</small></td>'));
      expect(html, isNot(contains('<code>')));
    });

    test('no heading without a title', () {
      expect(const HtmlRenderer().render(untitled()), startsWith('<table>\n'));
    });

    test('escapes labels', () {
      final t = Comparison(
        columns: ['<1KB>'],
        suiteHeader: 'A&B',
        suites: [
          ComparisonSuite('x<y', [
            ComparisonRow('a&b', [fixed(1)]),
          ]),
        ],
      );
      final html = const HtmlRenderer().render(t);
      expect(html, contains('<th>A&amp;B</th>'));
      expect(html, contains('<th>&lt;1KB&gt;</th>'));
      expect(html, contains('<td>x&lt;y</td>'));
      expect(html, contains('<td>a&amp;b</td>'));
    });
  });

  group('MarkdownRenderer', () {
    test('the full table: heading, bars, marks and ratios', () {
      expect(const MarkdownRenderer().render(table), '''
### Speed

| Algorithm | Library | small | large |
| --- | --- | --- | --- |
| Hash | A | `████████████████` <br> **1 GB/s** 🌟 | `████░░░░░░░░░░░░` <br> 250 MB/s |
|  | B | `████████░░░░░░░░` <br> 500 MB/s 🔻2x | `████████████████` <br> **1 GB/s** 🔺4x |
|  | C |  | `████████░░░░░░░░` <br> 500 MB/s 🔺2x |
| Solo | X | `████████████████` <br> **1 GB/s** 🌟 |  |

''');
    });

    test('no bars, no ratios, heading level 2', () {
      const r = MarkdownRenderer(
        style: CellStyle(barWidth: 0, ratios: false),
        headingLevel: 2,
      );
      final md = r.render(table);
      expect(md, startsWith('## Speed\n\n'));
      expect(md, contains('|  | B | 500 MB/s | **1 GB/s** 🌟 |'));
    });

    test('escapes pipes and newlines', () {
      final t = Comparison(
        columns: ['a|b'],
        suites: [
          ComparisonSuite('x\ny', [
            ComparisonRow('p|q', [null]),
          ]),
        ],
      );
      final md = const MarkdownRenderer().render(t);
      expect(md, contains(r'| a\|b |'));
      expect(md, contains(r'| x y | p\|q |  |'));
    });

    test('an infinite rate stays readable', () {
      final t = Comparison(columns: [
        'x'
      ], suites: [
        ComparisonSuite('g', [
          ComparisonRow('instant', [fixed(0, size: 8)]),
          ComparisonRow('slow', [fixed(1, size: 8)]),
        ]),
      ]);
      expect(const MarkdownRenderer().render(t), contains('Infinity'));
    });
  });

  group('measuredOn', () {
    Comparison on(Map<String, String> environment) =>
        Comparison(columns: ['x'], environment: environment);

    test('the summary the last table saved', () {
      expect(
          measuredOn([
            on({'summary': 'first'}),
            on({'summary': '8 logical processors; linux 6.1; Dart 3.5, AOT'}),
          ]),
          '8 logical processors; linux 6.1; Dart 3.5, AOT');
    });

    test('a run saved before 0.10.0: a line from its saved keys', () {
      final saved = {'runtime': 'aot', 'dart': '3.5.0', 'os': 'linux'};
      expect(
          measuredOn([
            on({...saved, 'cpus': '8'})
          ]),
          '8 logical processors; linux; Dart 3.5.0, AOT');
      expect(measuredOn([on(saved)]), 'linux; Dart 3.5.0, AOT');
      expect(
          measuredOn([
            on({'dart': '3.5.0'})
          ]),
          'Dart 3.5.0');
    });

    test('the largest peak memory of the programs whose tables they are', () {
      // Each program saves its peak with its last table.
      expect(
          measuredOn([
            on({'peakRss': '1024'}),
            on({'peakRss': '4096'}),
            on({}),
            on({'summary': 'linux', 'peakRss': '2048'}),
          ]),
          'linux; peak memory 4 KiB');
    });

    test('the peak memory the last table saved', () {
      expect(
          measuredOn([
            on({'summary': 'linux', 'peakRss': '1536'})
          ]),
          'linux; peak memory 1.5 KiB');
      expect(
          measuredOn([
            on({'os': 'linux', 'peakRss': '2048'})
          ]),
          'linux; peak memory 2 KiB');
      expect(
          measuredOn([
            on({'summary': 'linux', 'peakRss': 'much'})
          ]),
          'linux');
      expect(
          measuredOn([
            on({'peakRss': '1536'})
          ]),
          isNull);
    });

    test('nothing to say: no tables, or a run on the web', () {
      expect(measuredOn([]), isNull);
      expect(
          measuredOn([
            on({'runtime': 'js', 'time': 'now'})
          ]),
          isNull);
    });
  });

  group('TextRenderer', () {
    test('the full table: one block per suite, aligned', () {
      expect(
        const TextRenderer().render(table),
        'Speed\n'
        '=====\n'
        '\n'
        'Hash  small${' ' * 17}large\n'
        '  A   1 GB/s [best]${' ' * 9}250 MB/s (4x slower)\n'
        '  B   500 MB/s (2x slower)  1 GB/s [best]\n'
        '  C   -${' ' * 21}500 MB/s (2x slower)\n'
        '\n'
        'Solo  small${' ' * 10}large\n'
        '  X   1 GB/s [best]  -\n'
        '\n',
      );
    });

    test('a custom separator and no title', () {
      final text = const TextRenderer(separator: ' | ').render(untitled());
      expect(text, startsWith('Hash | small'));
    });

    test('a cell just below the best shows 1x slower; a tie, [best]', () {
      final text = const TextRenderer().render(oneColumn(null, {
        'a': fixed(1),
        'b': fixed(1.001),
        'c': fixed(1),
      }));
      expect(text, contains('  a  1 GB/s [best]\n'));
      expect(text, matches(RegExp(r'  b  \S+ MB/s \(1x slower\)\n')));
      expect(text, contains('  c  1 GB/s [best]\n'));
      expect(text, isNot(contains('≈')));
    });

    test('no slowdown against a time of 0', () {
      // The best score is infinite: the other cells show none.
      final text = const TextRenderer()
          .render(oneColumn(null, {'zero': fixed(0), 'one': fixed(1)}));
      expect(text, contains('  one   1 GB/s\n'));
      expect(text, isNot(contains('slower')));
    });
  });

  group('RichRenderer', () {
    /// [text] without its color escapes.
    String plain(String text) => text.replaceAll(RegExp('\x1b\\[[0-9;]*m'), '');

    test('the full table, without colors: a box per suite, aligned', () {
      /// A border of columns [widths] wide, with a space on either side.
      String rule(String left, String middle, String right, List<int> widths) =>
          '$left${[for (final w in widths) '─' * (w + 2)].join(middle)}'
          '$right\n';
      // Hash: its names 4 wide; small and large 13 (values 8, two spaces,
      // ranks 3).
      const hash = [4, 13, 13];
      // Solo: small 9 (value 6, two spaces, a star); large 5 (its header).
      const solo = [4, 9, 5];
      expect(
        const RichRenderer(color: false).render(table),
        'Speed\n'
        '${rule('╭', '┬', '╮', hash)}'
        '│ Hash │ small${' ' * 8} │ large${' ' * 8} │\n'
        '${rule('├', '┼', '┤', hash)}'
        '│ A    │   1 GB/s    ★ │ 250 MB/s  ↓4× │\n'
        '│ B    │ 500 MB/s  ↓2× │   1 GB/s    ★ │\n'
        '│ C    │ ${' ' * 7}-${' ' * 5} │ 500 MB/s  ↓2× │\n'
        '${rule('╰', '┴', '╯', hash)}'
        // No blank line between the boxes; one after the last.
        '${rule('╭', '┬', '╮', solo)}'
        '│ Solo │ small     │ large │\n'
        '${rule('├', '┼', '┤', solo)}'
        '│ X    │ 1 GB/s  ★ │ -     │\n'
        '${rule('╰', '┴', '╯', solo)}'
        '\n',
      );
    });

    test('colors: the same text, painted', () {
      final text = const RichRenderer().render(table);
      expect(plain(text), const RichRenderer(color: false).render(table));
      // The title, the suite and the headers in bold; the borders grey.
      expect(text, startsWith('\x1b[1mSpeed\x1b[0m\n\x1b[90m╭'));
      expect(text, contains('\x1b[1mHash\x1b[0m'));
      expect(text, contains('\x1b[1msmall\x1b[0m'));
      // A number in bold and its unit grey; a skipped cell's dash grey.
      expect(text, contains('\x1b[1m500\x1b[0m\x1b[90m MB/s\x1b[0m'));
      expect(text, contains('\x1b[90m-\x1b[0m'));
      // A slowdown red, the best a green star.
      expect(text, contains('\x1b[31m↓2×\x1b[0m'));
      expect(text, contains('   \x1b[1;32m★\x1b[0m '));
      // No title, no heading.
      expect(const RichRenderer().header(untitled()), '');
    });

    test('margins: grey, yellow above 2%, or left out', () {
      final narrow = withMargin(0.03); // 1.5%
      expect(const RichRenderer(color: false).render(narrow),
          contains('│ r │ 500 MB/s ±1.5%  ★ │'));
      expect(const RichRenderer().render(narrow),
          contains('\x1b[90m±1.5%\x1b[0m'));
      expect(
          const RichRenderer().render(withMargin(0.05)), // 2.5%
          contains('\x1b[33m±2.5%\x1b[0m'));
      expect(const RichRenderer(margins: false).render(narrow),
          isNot(contains('±')));
    });

    test('a value without a unit is bold whole', () {
      final own = Comparison(
        columns: ['c'],
        metric: Metric(name: 'own', score: (m) => 1, format: (m) => '7'),
        suites: [
          ComparisonSuite('g', [
            ComparisonRow('r', [fixed(1)])
          ]),
        ],
      );
      expect(const RichRenderer().suite(own, own.suites.single),
          contains(' \x1b[1m7\x1b[0m  \x1b[1;32m★\x1b[0m '));
    });

    test('a cell just below the best shows ↓1×; a tie, a star', () {
      final text = const RichRenderer(color: false).render(oneColumn(null, {
        'a': fixed(1),
        'b': fixed(1.001),
        'c': fixed(1),
      }));
      expect(text, contains('│ a │   1 GB/s    ★ │\n'));
      expect(text, matches(RegExp(r'│ b │ +\S+ MB/s  ↓1× │\n')));
      expect(text, contains('│ c │   1 GB/s    ★ │\n'));
    });

    test('no slowdown against a time of 0', () {
      final text = const RichRenderer(color: false)
          .render(oneColumn(null, {'zero': fixed(0), 'one': fixed(1)}));
      expect(text, matches(RegExp(r'│ one  │ +1 GB/s    │\n')));
      expect(text, isNot(contains('×')));
    });

    test('a suite wider than the terminal is plain text', () {
      // The Hash box is 40 characters wide.
      final hash = table.suites.first;
      expect(const RichRenderer(width: 40).suite(table, hash),
          const TextRenderer().suite(table, hash));
      expect(const RichRenderer(width: 41).suite(table, hash),
          startsWith('\x1b[90m╭'));
      // Plain text with the renderer's options.
      final margined = withMargin(0.03);
      final narrow = const RichRenderer(width: 10, margins: false)
          .suite(margined, margined.suites.single);
      expect(
          narrow,
          const TextRenderer(margins: false)
              .suite(margined, margined.suites.single));
      expect(narrow, isNot(contains('±')));
    });

    test('the footer: a blank line, the geomeans, then warnings', () {
      final t = geomeanTable();
      final w = t.warnings.single;
      const line = 'base ↓1.26× · crypto ↓1.59× · z ★';
      expect(const RichRenderer(color: false).footer(t),
          '\nGeomean: $line\n\nWarning: $w\n\n');
      final painted = const RichRenderer().footer(t);
      expect(plain(painted), '\nGeomean: $line\n\nWarning: $w\n\n');
      expect(painted, contains('\x1b[31m↓1.26×\x1b[0m'));
      expect(painted, contains('z \x1b[1;32m★\x1b[0m'));
      expect(painted, contains('\x1b[33mWarning:\x1b[0m $w'));
      expect(const RichRenderer(color: false, showWarnings: false).footer(t),
          '\nGeomean: $line\n\n');
      expect(const RichRenderer(showWarnings: false).footer(warned()), '\n');
    });

    test('notes on lines of their own, and no trailer', () {
      expect(const RichRenderer(color: false).notes(['a', 'b']),
          'Note: a\nNote: b\n\n');
      expect(const RichRenderer().notes(['a']), '\x1b[90mNote:\x1b[0m a\n\n');
      expect(const RichRenderer().notes([]), '');
      expect(const RichRenderer(showWarnings: false).notes(['a']), '');
      expect(const RichRenderer().trailer('x'), '');
    });
  });

  group('JsonRenderer', () {
    test('writes the table as one line of JSON, nothing per suite', () {
      final t = similarRows();
      const r = JsonRenderer();
      expect(r.header(t), '');
      expect(r.suite(t, t.suites.single), '');
      final text = r.render(t);
      expect(text, endsWith('}\n'));
      expect(text.trim(), isNot(contains('\n')));
      expect(jsonDecode(text), t.toJson());
    });
  });

  group('CellStyle', () {
    final cell = ComparisonCell(
      measurement: fixed(1),
      score: 1,
      best: 100,
      isBaseline: false,
      ratio: 1.001,
    );

    test('a measured bar fills at least one block', () {
      expect(const CellStyle(barWidth: 4).bar(cell), '█░░░');
    });

    test('a ratio that rounds to 1 still shows, as 1x', () {
      expect(const CellStyle().marks(cell), '🔺1x');
    });

    test('a best cell whose ratio rounds to 1 shows it, not the best mark', () {
      final best = ComparisonCell(
        measurement: fixed(1),
        score: 1,
        best: 1,
        isBaseline: false,
        ratio: 0.999,
        isSimilar: true,
      );
      expect(best.isBest, isTrue);
      expect(const CellStyle().marks(best), '🔻1x');
    });

    test('a similar cell still shows its ratio', () {
      final similar = ComparisonCell(
        measurement: fixed(1),
        score: 1,
        best: 2,
        isBaseline: false,
        ratio: 0.8,
        isSimilar: true,
      );
      expect(const CellStyle().marks(similar), '🔻1.25x');
    });
  });

  group('equal cells', () {
    test('show 1x in Markdown and HTML', () {
      final t = similarRows();
      // 10 us per run, from one process: no confidence margin.
      expect(const MarkdownRenderer().render(t),
          contains('| B | `██░░░░░░░░░░░░░░` <br> 100 MB/s 🔺1x |'));
      expect(const HtmlRenderer().render(t),
          contains('<small>100 MB/s &#128314;1x</small>'));
    });
  });

  group('confidence margins', () {
    test('follow the time in every format', () {
      final t = withMargin(0.03); // 1.5%
      expect(const MarkdownRenderer().render(t),
          contains('<br> **500 MB/s** ±1.5% 🌟 |'));
      expect(const HtmlRenderer().render(t),
          contains('<small><b>500 MB/s</b> ±1.5% &#127775;</small>'));
      expect(const TextRenderer().render(t),
          contains('  r  500 MB/s ±1.5% [best]'));
    });

    test('a margin that rounds to 0 shows as 0%', () {
      expect(const TextRenderer().render(withMargin(0.0005)),
          contains('500 MB/s ±0% [best]'));
    });

    test('can be turned off in every format', () {
      final t = withMargin(0.03);
      expect(const MarkdownRenderer(style: CellStyle(margins: false)).render(t),
          isNot(contains('±')));
      expect(const HtmlRenderer(style: CellStyle(margins: false)).render(t),
          isNot(contains('±')));
      expect(
          const TextRenderer(margins: false).render(t), isNot(contains('±')));
    });
  });

  group('warnings in the footer', () {
    test('listed by every format', () {
      final t = warned();
      final w = t.warnings.single;
      expect(const HtmlRenderer().footer(t),
          '</tbody>\n</table>\n\n> **Warning:** $w\n\n');
      expect(const MarkdownRenderer().footer(t), '\n> **Warning:** $w\n\n');
      expect(const TextRenderer().footer(t), 'Warning: $w\n\n');
    });

    test('left out when told not to', () {
      final t = warned();
      expect(const HtmlRenderer(showWarnings: false).footer(t),
          '</tbody>\n</table>\n\n');
      expect(const MarkdownRenderer(showWarnings: false).footer(t), '\n');
      expect(const TextRenderer(showWarnings: false).footer(t), '');
    });
  });

  group('geomeans in the footer', () {
    const line = 'crypto 1.41x slower (4 cells) · z 1x faster (2 cells)';

    test('shown by every format, before the warnings', () {
      final t = geomeanTable();
      // The time of 0 warns.
      final w = t.warnings.single;
      expect(
          const HtmlRenderer().footer(t),
          '</tbody>\n</table>\n\n> **Geomean vs baseline:** $line\n\n'
          '> **Warning:** $w\n\n');
      expect(const MarkdownRenderer().footer(t),
          '\n> **Geomean vs baseline:** $line\n\n> **Warning:** $w\n\n');
      // Text: against the best of each column. A best cell counts as 1;
      // base: 1, 1 and 2; crypto: 4, 1 and 1; z: best in every cell it
      // has, so the winner. The cells against the best of md5 a, a time of
      // 0, are left out; solo is in one suite only.
      const best = 'base 1.26x slower · crypto 1.59x slower · z [best]';
      expect(
          const TextRenderer().footer(t), 'Geomean: $best\n\nWarning: $w\n\n');
      expect(
          const TextRenderer().render(t),
          endsWith(' -\n\nGeomean: $best\n\n'
              'Warning: $w\n\n'));
    });

    test('text and terminal: the winner need not be best in any one cell', () {
      // x is 1 and 4 times slower than the best, 2 on geometric mean; y
      // is 2 and 1 times slower, 1.41 on geometric mean, so x is 1.41
      // times slower than y.
      final t = Comparison(columns: [
        'c'
      ], suites: [
        ComparisonSuite('A', [
          ComparisonRow('x', [fixed(1)]),
          ComparisonRow('y', [fixed(2)]),
        ]),
        ComparisonSuite('B', [
          ComparisonRow('x', [fixed(4)]),
          ComparisonRow('y', [fixed(1)]),
        ]),
      ]);
      expect(const TextRenderer().footer(t),
          'Geomean: x 1.41x slower · y [best]\n\n');
      expect(const RichRenderer(color: false).footer(t),
          '\nGeomean: x ↓1.41× · y ★\n\n');
    });

    test('text and terminal: none for fewer than two rows to compare', () {
      // Only x is in both suites.
      final t = Comparison(columns: [
        'c'
      ], suites: [
        ComparisonSuite('A', [
          ComparisonRow('x', [fixed(1)]),
          ComparisonRow('y', [fixed(2)]),
        ]),
        ComparisonSuite('B', [
          ComparisonRow('x', [fixed(4)]),
          ComparisonRow('z', [fixed(1)]),
        ]),
      ]);
      expect(const TextRenderer().footer(t), '');
      expect(const RichRenderer(color: false).footer(t), '\n');
    });

    test('left out of Markdown and HTML when cells show no ratios', () {
      final t = geomeanTable();
      const style = CellStyle(ratios: false);
      expect(const HtmlRenderer(style: style, showWarnings: false).footer(t),
          '</tbody>\n</table>\n\n');
      expect(
          const MarkdownRenderer(style: style, showWarnings: false).footer(t),
          '\n');
    });
  });

  group('notes', () {
    const notes = ['a', 'b'];

    test('Markdown and HTML quote each note', () {
      expect(const MarkdownRenderer().notes(notes),
          '> **Note:** a\n> **Note:** b\n\n');
      expect(const HtmlRenderer().notes(notes),
          '> **Note:** a\n> **Note:** b\n\n');
    });

    test('text writes each note on a line', () {
      expect(const TextRenderer().notes(notes), 'Note: a\nNote: b\n\n');
    });

    test('nothing for no notes', () {
      expect(const MarkdownRenderer().notes([]), '');
      expect(const HtmlRenderer().notes([]), '');
      expect(const TextRenderer().notes([]), '');
    });

    test('left out when told not to', () {
      expect(const MarkdownRenderer(showEnvironment: false).notes(notes), '');
      expect(const HtmlRenderer(showEnvironment: false).notes(notes), '');
      expect(const TextRenderer(showWarnings: false).notes(notes), '');
    });

    test('JSON and a renderer of your own write nothing', () {
      expect(const JsonRenderer().notes(notes), '');
      expect(const TsvRenderer().notes(notes), '');
    });

    test('notesOf gives the notes of all tables, each once, in order', () {
      Comparison on(Map<String, String> environment) =>
          Comparison(columns: const [], environment: environment);
      final jit = on({'runtime': 'jit'}).notes.single;
      final asserts = on({'asserts': 'on'}).notes.single;
      expect(
        notesOf([
          on({'runtime': 'aot'}),
          on({'asserts': 'on'}),
          on({'runtime': 'jit', 'asserts': 'on'}),
        ]),
        [asserts, jit],
      );
      expect(notesOf([]), isEmpty);
    });
  });

  group('trailer', () {
    test('Markdown and HTML quote where the benchmarks ran', () {
      expect(const MarkdownRenderer().trailer('a CPU; Dart'),
          '> Measured on a CPU; Dart\n');
      expect(const HtmlRenderer().trailer('a CPU; Dart'),
          '> Measured on a CPU; Dart\n');
    });

    test('left out when told not to', () {
      expect(const MarkdownRenderer(showEnvironment: false).trailer('x'), '');
      expect(const HtmlRenderer(showEnvironment: false).trailer('x'), '');
    });

    test('text, JSON and a renderer of your own write nothing', () {
      expect(const TextRenderer().trailer('x'), '');
      expect(const JsonRenderer().trailer('x'), '');
      expect(const TsvRenderer().trailer('x'), '');
    });
  });
}
