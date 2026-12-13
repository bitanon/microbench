// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Regression checks in code: save results as JSON, read them back, and
// compare a later run with them. On the command line, `--save` and
// `--baseline` do the same.
//
//   dart run example/regression_example.dart

import 'dart:convert';

import 'package:microbench/microbench.dart';

Future<Comparison> run(String Function(List<String>) join) => compareTable(
      columns: ['Rate'],
      suites: {
        'Join 1000 words': (_) => [
              SyncBenchmark.from('join', () => join(List.filled(1000, 'word'))),
            ],
      },
      metric: Metric.rate,
      options: MeasureOptions.quick,
    );

Future<void> main() async {
  // "Before": save the results. A file works the same way: one JSON line
  // per table, read back with Comparison.parseAll.
  final saved = '${jsonEncode((await run((w) => w.join())).toJson())}\n';

  // "After": the same benchmark, now doing twice the work.
  final after = await run((w) => w.join() + w.join());

  final diff = BenchmarkDiff(Comparison.parseAll(saved), [after]);
  print(diff.render());
  print('');

  for (final change in diff.regressions) {
    final percent = (change.ratio! - 1) * 100;
    print('Slower: ${change.label} by ${formatDecimal(percent, 0)}% '
        '(p = ${change.pValue?.toStringAsExponential(1)})');
  }
  // In CI, fail the job: exitCode = diff.regressions.isEmpty ? 0 : 1;
}
