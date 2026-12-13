// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('RunSettings.apply', () {
    test('fills in arguments, filters rows and reports the table', () async {
      final out = StringBuffer();
      final seen = <Comparison>[];
      final table = await RunSettings(
        options: single,
        filter: RegExp('T / Hash / [AB]'),
        renderer: const TextRenderer(),
        out: out,
        onComparison: seen.add,
      ).apply(() => compareTable(
            title: 'T',
            columns: ['small', 'large'],
            suites: sampleSuites(),
          ));
      expect(seen.single, same(table));
      expect(table.suites, hasLength(1)); // Solo filtered out entirely
      expect([for (final r in table.suites.single.rows) r.name], ['A', 'B']);
      expect(out.toString(), startsWith('T\n=\n\n'));
    });

    test('verify makes rows that disagree an error', () async {
      await expectLater(
        const RunSettings(verify: true, options: single)
            .apply(() => compareTable(columns: [
                  'x'
                ], suites: {
                  'g': (c) => [
                        SyncBenchmark.from('a', () => 1),
                        SyncBenchmark.from('b', () => 2),
                      ],
                })),
        throwsWith<ResultMismatchError>(
            'ResultMismatchError: "b" returned 2, but "a" returned 1'),
      );
    });
  });

  group('RunSettings.includes', () {
    test('matches the filter against "suite / row" without a title', () {
      final s = RunSettings(filter: RegExp(r'^g / r$'));
      expect(s.includes(null, 'g', 'r'), isTrue);
      expect(s.includes('t', 'g', 'r'), isFalse);
    });

    test('includes everything without a filter', () {
      expect(const RunSettings().includes('t', 'g', 'r'), isTrue);
    });
  });

  group('RunSettings.current', () {
    test('is the default outside apply', () {
      expect(RunSettings.current.options, isNull);
      expect(RunSettings.current.verify, isFalse);
    });
  });
}
