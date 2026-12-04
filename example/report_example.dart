// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Reports on disk (VM only): write a Markdown report with the machine
// details, then embed it into another file between marker comments.
// Writes into build/ so it leaves the project alone.
//
//   dart run example/report_example.dart

import 'dart:io';

import 'package:microbench/io.dart';

Future<void> main() async {
  Directory('build/report').createSync(recursive: true);

  // 1. A report file; everything written also goes to the console.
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

  // 2. Copy it into a README between the two marker lines.
  File('build/report/README.md').writeAsStringSync('''
# My package

<!-- file: build/report/BENCHMARK.md -->
<!-- end build/report/BENCHMARK.md -->
''');
  embedFile(
    source: 'build/report/BENCHMARK.md',
    target: 'build/report/README.md',
  );
  print('\nEmbedded into build/report/README.md');
}
