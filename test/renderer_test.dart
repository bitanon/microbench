// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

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

  Comparison retitled(String? title) => Comparison(
        title: title,
        columns: table.columns,
        groups: table.groups,
        groupHeader: table.groupHeader,
        rowHeader: table.rowHeader,
      );

  group('HtmlTableRenderer', () {
    test('full table', () {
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

    test('no bars, no heading', () {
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
      expect(
        const HtmlTableRenderer().render(retitled(null)),
        startsWith('<table>\n'),
      );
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
    test('full table', () {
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
  });

  group('TextTableRenderer', () {
    test('full table', () {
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

    test('custom separator, no title', () {
      final text =
          const TextTableRenderer(separator: ' | ').render(retitled(null));
      expect(text, startsWith('Hash | small'));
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
    test(
        'a ratio that rounds to 1 keeps its arrow, or shows noise, never the best mark',
        () {
      expect(const CellStyle().marks(cell), '🔺1x');
      final best = ComparisonCell(
        measurement: fixed(1),
        score: 1,
        best: 1,
        isBaseline: false,
        ratio: 0.999,
        isSimilar: true,
      );
      expect(best.isBest, isTrue);
      expect(const CellStyle().marks(best), '〰️');
    });
  });

  group('confidence margins', () {
    // 2 us per run over 1000 bytes is 4 Gbps; a margin of 0.03 us is 1.5%.
    final table = Comparison(
        columns: ['c'],
        title: 'T',
        baseline: null,
        groups: [
          ComparisonGroup('g', [
            ComparisonRow('r', [
              const Measurement(
                runtimeMicros: 2,
                bestMicros: 2,
                worstMicros: 2,
                deviationMicros: 0,
                runs: 1,
                samples: 1,
                size: 1000,
                marginMicros: 0.03,
              ),
            ]),
          ]),
        ]);

    test('follow the time in every format', () {
      expect(const MarkdownTableRenderer().render(table),
          contains('<br> **4 Gbps** ±1.5% 🌟 |'));
      expect(const HtmlTableRenderer().render(table),
          contains('<small><b>4 Gbps</b> ±1.5% &#127775;</small>'));
      expect(const TextTableRenderer().render(table),
          contains('  r  4 Gbps ±1.5% [best]'));
    });

    test('a margin that rounds to 0 shows as 0%', () {
      final tiny = Comparison(
          columns: ['c'],
          baseline: null,
          groups: [
            ComparisonGroup('g', [
              ComparisonRow('r', [
                const Measurement(
                  runtimeMicros: 2,
                  bestMicros: 2,
                  worstMicros: 2,
                  deviationMicros: 0,
                  runs: 1,
                  samples: 1,
                  size: 1000,
                  marginMicros: 0.0005,
                ),
              ]),
            ]),
          ]);
      expect(const TextTableRenderer().render(tiny),
          contains('4 Gbps ±0% [best]'));
    });

    test('can be turned off', () {
      expect(
          const MarkdownTableRenderer(style: CellStyle(margins: false))
              .render(table),
          isNot(contains('±')));
      expect(
          const HtmlTableRenderer(style: CellStyle(margins: false))
              .render(table),
          isNot(contains('±')));
      expect(const TextTableRenderer(margins: false).render(table),
          isNot(contains('±')));
    });
  });
}
