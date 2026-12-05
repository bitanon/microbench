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
  await compare(
    'Repeat one char, 100 times',
    {
      'StringBuffer': () =>
          (StringBuffer()..writeAll(List.filled(100, 'x'))).toString(),
      '* operator': () => 'x' * 100,
    },
    options: BenchmarkOptions.quick,
    out: report,
    renderer: const HtmlTableRenderer(),
  );
  report.writeln('> ${environmentSummary()}');
  report.close();
}
