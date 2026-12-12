// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

/// 2 us per run over 1000 bytes (4 Gbps) with a confidence margin of
/// [margin] us.
Comparison withMargin(double margin) => Comparison(
    columns: ['c'],
    title: 'T',
    baseline: null,
    groups: [
      ComparisonGroup('g', [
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
      groups: [
        ComparisonGroup('g', [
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
    table = await runComparison(
      title: 'Speed',
      columns: ['small', 'large'],
      groupHeader: 'Algorithm',
      rowHeader: 'Library',
      groups: sampleGroups(),
    );
  });

  Comparison untitled() => Comparison(
        columns: table.columns,
        groups: table.groups,
        groupHeader: table.groupHeader,
        rowHeader: table.rowHeader,
      );

  group('HtmlTableRenderer', () {
    test('the full table: heading, rowspans, bars, marks and ratios', () {
      expect(const HtmlTableRenderer().render(table), '''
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
    <td><code>████████████████</code> <br> <small><b>8 Gbps</b> &#127775;</small></td>
    <td><code>████░░░░░░░░░░░░</code> <br> <small>2 Gbps</small></td>
  </tr>
  <tr>
    <td>B</td>
    <td><code>████████░░░░░░░░</code> <br> <small>4 Gbps &#128315;2x</small></td>
    <td><code>████████████████</code> <br> <small><b>8 Gbps</b> &#128314;4x</small></td>
  </tr>
  <tr>
    <td>C</td>
    <td></td>
    <td><code>████████░░░░░░░░</code> <br> <small>4 Gbps &#128314;2x</small></td>
  </tr>
  <tr>
    <td>Solo</td>
    <td>X</td>
    <td><code>████████████████</code> <br> <small><b>8 Gbps</b> &#127775;</small></td>
    <td></td>
  </tr>
</tbody>
</table>

''');
    });

    test('no bars and no heading, with a custom best mark', () {
      const r = HtmlTableRenderer(
        style: CellStyle(barWidth: 0, bestMark: '*'),
        headingLevel: 0,
      );
      final html = r.render(table);
      expect(html, startsWith('<table>\n'));
      expect(html, contains('<td><small><b>8 Gbps</b> *</small></td>'));
      expect(html, isNot(contains('<code>')));
    });

    test('no heading without a title', () {
      expect(const HtmlTableRenderer().render(untitled()),
          startsWith('<table>\n'));
    });

    test('escapes labels', () {
      final t = Comparison(
        columns: ['<1KB>'],
        groupHeader: 'A&B',
        groups: [
          ComparisonGroup('x<y', [
            ComparisonRow('a&b', [fixed(1)]),
          ]),
        ],
      );
      final html = const HtmlTableRenderer().render(t);
      expect(html, contains('<th>A&amp;B</th>'));
      expect(html, contains('<th>&lt;1KB&gt;</th>'));
      expect(html, contains('<td>x&lt;y</td>'));
      expect(html, contains('<td>a&amp;b</td>'));
    });
  });

  group('MarkdownTableRenderer', () {
    test('the full table: heading, bars, marks and ratios', () {
      expect(const MarkdownTableRenderer().render(table), '''
### Speed

| Algorithm | Library | small | large |
| --- | --- | --- | --- |
| Hash | A | `████████████████` <br> **8 Gbps** 🌟 | `████░░░░░░░░░░░░` <br> 2 Gbps |
|  | B | `████████░░░░░░░░` <br> 4 Gbps 🔻2x | `████████████████` <br> **8 Gbps** 🔺4x |
|  | C |  | `████████░░░░░░░░` <br> 4 Gbps 🔺2x |
| Solo | X | `████████████████` <br> **8 Gbps** 🌟 |  |

''');
    });

    test('no bars, no ratios, heading level 2', () {
      const r = MarkdownTableRenderer(
        style: CellStyle(barWidth: 0, ratios: false),
        headingLevel: 2,
      );
      final md = r.render(table);
      expect(md, startsWith('## Speed\n\n'));
      expect(md, contains('|  | B | 4 Gbps | **8 Gbps** 🌟 |'));
    });

    test('escapes pipes and newlines', () {
      final t = Comparison(
        columns: ['a|b'],
        groups: [
          ComparisonGroup('x\ny', [
            ComparisonRow('p|q', [null]),
          ]),
        ],
      );
      final md = const MarkdownTableRenderer().render(t);
      expect(md, contains(r'| a\|b |'));
      expect(md, contains(r'| x y | p\|q |  |'));
    });

    test('an infinite rate stays readable', () {
      final t = Comparison(columns: [
        'x'
      ], groups: [
        ComparisonGroup('g', [
          ComparisonRow('instant', [fixed(0, size: 8)]),
          ComparisonRow('slow', [fixed(1, size: 8)]),
        ]),
      ]);
      expect(const MarkdownTableRenderer().render(t), contains('Infinity'));
    });
  });

  group('TextTableRenderer', () {
    test('the full table: one block per group, aligned', () {
      expect(
        const TextTableRenderer().render(table),
        'Speed\n'
        '=====\n'
        '\n'
        'Hash  small${' ' * 15}large\n'
        '  A   8 Gbps [best]${' ' * 7}2 Gbps\n'
        '  B   4 Gbps (2x slower)  8 Gbps [best] (4x faster)\n'
        '  C   -${' ' * 19}4 Gbps (2x faster)\n'
        '\n'
        'Solo  small${' ' * 10}large\n'
        '  X   8 Gbps [best]  -\n'
        '\n',
      );
    });

    test('a custom separator and no title', () {
      final text = const TextTableRenderer(separator: ' | ').render(untitled());
      expect(text, startsWith('Hash | small'));
    });
  });

  group('JsonTableRenderer', () {
    test('writes the table as one line of JSON, nothing per group', () {
      final t = similarRows();
      const r = JsonTableRenderer();
      expect(r.header(t), '');
      expect(r.group(t, t.groups.single), '');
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
    test('show 1x in every format', () {
      final t = similarRows();
      // 10 us per run, from one process: no confidence margin.
      expect(const MarkdownTableRenderer().render(t),
          contains('| B | `██░░░░░░░░░░░░░░` <br> 800 Mbps 🔺1x |'));
      expect(const HtmlTableRenderer().render(t),
          contains('<small>800 Mbps &#128314;1x</small>'));
      final text = const TextTableRenderer().render(t);
      expect(text, contains('  B  800 Mbps (1x faster)\n'));
      expect(text, isNot(contains('≈')));
    });
  });

  group('confidence margins', () {
    test('follow the time in every format', () {
      final t = withMargin(0.03); // 1.5%
      expect(const MarkdownTableRenderer().render(t),
          contains('<br> **4 Gbps** ±1.5% 🌟 |'));
      expect(const HtmlTableRenderer().render(t),
          contains('<small><b>4 Gbps</b> ±1.5% &#127775;</small>'));
      expect(const TextTableRenderer().render(t),
          contains('  r  4 Gbps ±1.5% [best]'));
    });

    test('a margin that rounds to 0 shows as 0%', () {
      expect(const TextTableRenderer().render(withMargin(0.0005)),
          contains('4 Gbps ±0% [best]'));
    });

    test('can be turned off in every format', () {
      final t = withMargin(0.03);
      expect(
          const MarkdownTableRenderer(style: CellStyle(margins: false))
              .render(t),
          isNot(contains('±')));
      expect(
          const HtmlTableRenderer(style: CellStyle(margins: false)).render(t),
          isNot(contains('±')));
      expect(const TextTableRenderer(margins: false).render(t),
          isNot(contains('±')));
    });
  });

  group('warnings in the footer', () {
    test('listed by every format', () {
      final t = warned();
      final w = t.warnings.single;
      expect(const HtmlTableRenderer().footer(t),
          '</tbody>\n</table>\n\n> **Warning:** $w\n\n');
      expect(
          const MarkdownTableRenderer().footer(t), '\n> **Warning:** $w\n\n');
      expect(const TextTableRenderer().footer(t), 'Warning: $w\n\n');
    });

    test('left out when told not to', () {
      final t = warned();
      expect(const HtmlTableRenderer(showWarnings: false).footer(t),
          '</tbody>\n</table>\n\n');
      expect(const MarkdownTableRenderer(showWarnings: false).footer(t), '\n');
      expect(const TextTableRenderer(showWarnings: false).footer(t), '');
    });
  });

  group('trailer', () {
    test('Markdown and HTML quote where the benchmarks ran', () {
      expect(const MarkdownTableRenderer().trailer('a CPU; Dart'),
          '> Measured on a CPU; Dart\n');
      expect(const HtmlTableRenderer().trailer('a CPU; Dart'),
          '> Measured on a CPU; Dart\n');
    });

    test('left out when told not to', () {
      expect(
          const MarkdownTableRenderer(showEnvironment: false).trailer('x'), '');
      expect(const HtmlTableRenderer(showEnvironment: false).trailer('x'), '');
    });

    test('text, JSON and a renderer of your own write nothing', () {
      expect(const TextTableRenderer().trailer('x'), '');
      expect(const JsonTableRenderer().trailer('x'), '');
      expect(const CsvRenderer().trailer('x'), '');
    });
  });
}
