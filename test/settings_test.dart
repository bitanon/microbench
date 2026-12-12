// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('BenchmarkSettings.apply', () {
    test('fills in arguments, filters rows and reports the table', () async {
      final out = StringBuffer();
      final seen = <Comparison>[];
      final table = await BenchmarkSettings(
        options: single,
        filter: RegExp('T / Hash / [AB]'),
        renderer: const TextTableRenderer(),
        out: out,
        onComparison: seen.add,
      ).apply(() => runComparison(
            title: 'T',
            columns: ['small', 'large'],
            groups: sampleGroups(),
          ));
      expect(seen.single, same(table));
      expect(table.groups, hasLength(1)); // Solo filtered out entirely
      expect([for (final r in table.groups.single.rows) r.name], ['A', 'B']);
      expect(out.toString(), startsWith('T\n=\n\n'));
    });

    test('verify makes rows that disagree an error', () async {
      await expectLater(
        const BenchmarkSettings(verify: true, options: single)
            .apply(() => runComparison(columns: [
                  'x'
                ], groups: {
                  'g': (c) => [
                        SyncBenchmark.from('a', () => 1),
                        SyncBenchmark.from('b', () => 2),
                      ],
                })),
        throwsWith<OutputMismatchError>(
            'OutputMismatchError: "b" returned 2, but "a" returned 1'),
      );
    });
  });

  group('BenchmarkSettings.includes', () {
    test('matches the filter against "group / row" without a title', () {
      final s = BenchmarkSettings(filter: RegExp(r'^g / r$'));
      expect(s.includes(null, 'g', 'r'), isTrue);
      expect(s.includes('t', 'g', 'r'), isFalse);
    });

    test('includes everything without a filter', () {
      expect(const BenchmarkSettings().includes('t', 'g', 'r'), isTrue);
    });
  });

  group('BenchmarkSettings.current', () {
    test('is the default outside apply', () {
      expect(BenchmarkSettings.current.options, isNull);
      expect(BenchmarkSettings.current.verify, isFalse);
    });
  });
}
