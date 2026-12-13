// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Reports on disk (VM only): write an HTML table into a Markdown report,
// with the machine details. Writes into build/ so it leaves the project
// alone.
//
//   dart run example/report_example.dart

import 'package:microbench/io.dart';

Future<void> main() async {
  // Everything written also goes to the console; folders are created.
  final report = ReportFile('build/report/BENCHMARK.md');
  report.writeln('## Benchmarks\n');
  await compareTable(
    columns: ['Rate'],
    suites: {
      'Repeat one char, 100 times': (_) => [
            SyncBenchmark.from(
                'StringBuffer',
                () => (StringBuffer()..writeAll(List.filled(100, 'x')))
                    .toString()),
            SyncBenchmark.from('* operator', () => 'x' * 100),
          ],
    },
    metric: Metric.rate,
    options: MeasureOptions.quick,
    out: report,
    renderer: const HtmlRenderer(),
  );
  report.writeln('> ${describeEnvironment()}');
  report.close();
}
