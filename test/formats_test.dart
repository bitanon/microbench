// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The formats for other tools: Go's benchmark format and CSV.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

Measurement mean(List<double> micros, {int size = 0, int? runs}) =>
    Measurement.fromSamples(micros,
        size: size, runs: runs, statistic: Statistic.mean);

Comparison tableOf(
  Map<String, List<Measurement?>> rows, {
  String? title = 'T',
  String suite = 'g',
  List<String> columns = const ['x'],
  Metric metric = Metric.throughput,
  Map<String, String> environment = const {},
  int? baseline = 0,
}) =>
    Comparison(
      title: title,
      columns: columns,
      metric: metric,
      environment: environment,
      baseline: baseline,
      suites: [
        ComparisonSuite(suite, [
          for (final e in rows.entries) ComparisonRow(e.key, e.value),
        ]),
      ],
    );

void main() {
  group('GoBenchRenderer', () {
    const go = GoBenchRenderer();

    test('the environment as configuration, then one line per sample', () {
      final t = tableOf(
        {
          'r': [
            mean([2, 4], size: 64)
          ],
        },
        environment: {'os': 'linux', 'peakRss': '1', 'my key': 'a b'},
      );
      expect(go.render(t).split('\n'), [
        'os: linux',
        'peak-rss: 1',
        'my_key: a b',
        'Unit MB/s better=higher',
        '',
        'statistic: mean',
        // 64 bytes in 2 µs and in 4 µs.
        'BenchmarkT/g/r/x 1 2000 ns/op 32 MB/s',
        'BenchmarkT/g/r/x 1 4000 ns/op 16 MB/s',
        '',
      ]);
    });

    test('the parts are the header, each suite, and an empty footer', () {
      final t = tableOf({
        'r': [
          mean([2])
        ],
      });
      expect(go.header(t), 'Unit MB/s better=higher\n\n');
      expect(go.suite(t, t.suites.single),
          'statistic: mean\nBenchmarkT/g/r/x 1 2000 ns/op\n');
      expect(go.footer(t), '');
      expect(go.notes(['n']), '');
      expect(go.trailer('here'), '');
    });

    test('no bytes per second for another metric or a cell without a size', () {
      final rate = tableOf({
        'r': [
          mean([2], size: 64)
        ],
      }, metric: Metric.rate);
      expect(
          go.render(rate), 'statistic: mean\nBenchmarkT/g/r/x 1 2000 ns/op\n');
      final sizeless = tableOf({
        'r': [
          mean([2])
        ],
      });
      expect(go.suite(sizeless, sizeless.suites.single),
          endsWith('BenchmarkT/g/r/x 1 2000 ns/op\n'));
    });

    test('the count is the runs of one sample; fractions are kept', () {
      final t = tableOf({
        'r': [
          mean([0.0015, 0.0025], runs: 2000)
        ],
      }, metric: Metric.runtime);
      expect(go.suite(t, t.suites.single).split('\n'), [
        'statistic: mean',
        'BenchmarkT/g/r/x 1000 1.5 ns/op',
        'BenchmarkT/g/r/x 1000 2.5 ns/op',
        '',
      ]);
    });

    test('a cell without samples writes its time once', () {
      final t = tableOf({
        'r': [fixed(10, size: 1000), null],
        'zero': [
          const Measurement(
            runtimeMicros: 0,
            bestMicros: 0,
            worstMicros: 0,
            deviationMicros: 0,
            runs: 0,
            samples: 0,
            size: 8,
          ),
          null,
        ],
      }, columns: [
        'x',
        'skipped'
      ]);
      expect(go.suite(t, t.suites.single).split('\n'), [
        'statistic: trimmed-mean',
        // 1000 bytes in 10 µs, in one batch of 1000 runs.
        'BenchmarkT/g/r/x 1000 10000 ns/op 100 MB/s',
        // No time: no rate, and a count of at least 1.
        'BenchmarkT/g/zero/x 1 0 ns/op',
        '',
      ]);
    });

    test('names each statistic where it changes', () {
      final t = tableOf({
        'a': [
          mean([1])
        ],
        'b': [
          mean([1])
        ],
        'c': [
          sampled([1])
        ],
      }, metric: Metric.rate);
      expect(go.suite(t, t.suites.single).split('\n'), [
        'statistic: mean',
        'BenchmarkT/g/a/x 1 1000 ns/op',
        'BenchmarkT/g/b/x 1 1000 ns/op',
        'statistic: p10',
        'BenchmarkT/g/c/x 1 1000 ns/op',
        '',
      ]);
    });

    test('names: no spaces or slashes, a capital first, no -N ending', () {
      String name(Comparison t) =>
          go.suite(t, t.suites.single).split('\n')[1].split(' ').first;
      final one = [
        mean([1])
      ];
      expect(
          name(tableOf({'+ operator': one},
              title: 'join  1000 words', suite: 'a/b', columns: ['size=64'])),
          'BenchmarkJoin_1000_words/a_b/+_operator/size=64');
      // No title: the suite comes first.
      expect(name(tableOf({'r': one}, title: null, suite: 'sha-256')),
          'BenchmarkSha-256/r/x');
      expect(name(tableOf({'r': one}, title: ' ', suite: '8 bytes')),
          'Benchmark8_bytes/r/x');
      // Go would read a final -8 as the processor count.
      expect(name(tableOf({'r': one}, columns: ['utf-8'])),
          'BenchmarkT/g/r/utf-8_');
    });
  });

  group('CsvRenderer', () {
    const csv = CsvRenderer();
    const header = 'title,suite,row,column,ns_per_run,margin_pct,size,ratio,'
        'samples,runs,outliers';

    test('one line per measured cell, in base units', () {
      final t = tableOf({
        // The baseline: 3 µs.
        'slow': [
          mean([2, 4], size: 64),
          null
        ],
        // 1.5 µs: twice the baseline's throughput.
        'fast': [
          mean([1, 2], size: 64),
          mean([0.00125], runs: 8)
        ],
      }, columns: [
        'x',
        'y'
      ]);
      expect(csv.render(t).split('\n'), [
        header,
        'T,g,slow,x,3000,,64,,2,2,0',
        'T,g,fast,x,1500,,64,2,2,2,0',
        'T,g,fast,y,1.25,,0,,1,8,0',
        '',
      ]);
    });

    test('the parts are the header, each suite, and an empty footer', () {
      final t = tableOf({
        'r': [
          mean([2])
        ],
      }, title: null, baseline: null);
      expect(csv.header(t), '$header\n');
      expect(csv.suite(t, t.suites.single), ',g,r,x,2000,,0,,1,1,0\n');
      expect(csv.footer(t), '');
      expect(csv.notes(['n']), '');
      expect(csv.trailer('here'), '');
    });

    test('the margin as a percentage, and the outliers', () {
      const pooled = Measurement(
        runtimeMicros: 2,
        bestMicros: 1,
        worstMicros: 3,
        deviationMicros: 1,
        runs: 30,
        samples: 3,
        marginMicros: 0.5,
      );
      final t = tableOf({
        'p': [pooled],
        'o': [
          mean([1, 1, 1, 1, 1, 1, 1, 1, 1, 11])
        ],
      }, metric: Metric.runtime, baseline: null);
      expect(csv.suite(t, t.suites.single).split('\n'), [
        'T,g,p,x,2000,25,0,,3,30,0',
        'T,g,o,x,2000,,0,,10,10,1',
        '',
      ]);
    });

    test('quotes a field with a comma, a quote or a line break', () {
      final t = tableOf(
          {
            'say "hi"': [
              mean([1])
            ],
          },
          title: 'a,b',
          suite: 'two\nlines',
          columns: ['plain text']);
      expect(csv.suite(t, t.suites.single),
          '"a,b","two\nlines","say ""hi""",plain text,1000,,0,,1,1,0\n');
    });
  });
}
