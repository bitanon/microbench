// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('compare', () {
    test('prints a text table of the rate by default', () async {
      final out = StringBuffer();
      final t = await compare(
        'join',
        {'a': () => 'x' * 10, 'b': () => 'x' * 10},
        options: single,
        out: out,
      );
      expect(t.metric, same(Metric.rate));
      expect(t.columns, ['Rate']);
      expect(t.groups.single.name, 'join');
      expect([for (final r in t.groups.single.rows) r.name], ['a', 'b']);
      expect(out.toString(), startsWith('join  Rate'));
    });

    test('throughput with a size, in the given renderer', () async {
      final out = StringBuffer();
      final t = await compare(
        'copy',
        {
          'a': () => List.of(const [1, 2, 3])
        },
        size: 3,
        options: single,
        out: out,
        renderer: const MarkdownTableRenderer(),
      );
      expect(t.metric, same(Metric.throughput));
      expect(t.groups.single.rows.single.cells.single!.size, 3);
      expect(
          out.toString(), startsWith('| Benchmark | Variant | Throughput |'));
    });

    test('takes its output and options from the settings', () async {
      final out = StringBuffer();
      await BenchmarkSettings(out: out, options: single)
          .apply(() => compare('x', {'a': () => 1}));
      expect(out.toString(), startsWith('x '));
    });
  });

  group('matrix', () {
    test('one column per case, labeled by its size', () async {
      final t = await matrix<List<int>>(
        'sum',
        cases: [List.filled(16, 1), List.filled(1024, 1)],
        size: (data) => data.length,
        variants: {
          'loop': (data) {
            var s = 0;
            for (final x in data) {
              s += x;
            }
            return s;
          },
          'fold': (data) => data.fold<int>(0, (a, b) => a + b),
        },
        options: single,
        verify: true,
        out: StringBuffer(),
      );
      expect(t.columns, ['16B', '1KB']);
      expect(t.metric, same(Metric.throughput));
      expect(t.groups.single.rows.first.cells[1]!.size, 1024);
    });

    test('without a size: labeled by toString, measured as a rate', () async {
      final t = await matrix<int>(
        'n',
        cases: [1, 2],
        variants: {'id': (n) => n},
        options: single,
        out: StringBuffer(),
      );
      expect(t.columns, ['1', '2']);
      expect(t.metric, same(Metric.rate));
    });

    test('a label function and a metric of its own', () async {
      final t = await matrix<int>(
        'n',
        cases: [1],
        label: (n) => 'n=$n',
        variants: {'id': (n) => n},
        metric: Metric.runtime,
        options: single,
        out: StringBuffer(),
      );
      expect(t.columns, ['n=1']);
      expect(t.metric, same(Metric.runtime));
    });

    test('verify makes variants that disagree an error', () async {
      await expectLater(
        matrix<int>(
          'n',
          cases: [1],
          variants: {'id': (n) => n, 'double': (n) => n * 2},
          options: single,
          verify: true,
          out: StringBuffer(),
        ),
        throwsWith<OutputMismatchError>(
            'OutputMismatchError: "double" returned 2, but "id" returned 1'),
      );
    });
  });
}
