// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// `runComparison`: full control over a table with several groups and
// columns, skipped cells, a custom metric, and every built-in renderer.
//
//   dart run example/table_example.dart

import 'dart:convert';

import 'package:microbench/microbench.dart';

const sizes = [64, 4096, 262144];

/// Nanoseconds per byte: lower is better, so the score is the speed.
final nsPerByte = Metric(
  name: 'ns/byte',
  score: (m) => m.speed,
  format: (m) => '${formatDecimal(m.runtimeMicros * 1000 / m.size, 3)} ns/B',
);

Future<void> main() async {
  final data = [for (final n in sizes) List.generate(n, (i) => i & 0xff)];

  final table = await runComparison(
    title: 'Copying bytes',
    columns: [for (final n in sizes) formatSize(n)],
    groupHeader: 'Task',
    rowHeader: 'Method',
    metric: Metric.throughput,
    options: BenchmarkOptions.quick,
    groups: {
      // Called once per column: return that column's benchmarks. The first
      // is the baseline the others are compared with.
      'Copy a list': (c) => [
            SyncBenchmark.from('List.of', () => List.of(data[c]),
                size: sizes[c]),
            SyncBenchmark.from('toList', () => data[c].toList(),
                size: sizes[c]),
            // Keep the row, but skip the slow case on big inputs.
            sizes[c] > 4096
                ? const SkippedBenchmark('element by element')
                : SyncBenchmark.from('element by element', () {
                    final out = <int>[];
                    for (final x in data[c]) {
                      out.add(x);
                    }
                    return out;
                  }, size: sizes[c]),
          ],
      'Encode as base64': (c) => [
            SyncBenchmark.from('base64.encode', () => base64.encode(data[c]),
                size: sizes[c]),
          ],
    },
  );

  // Render the same results any number of ways.
  print(const TextTableRenderer().render(table));
  print(const MarkdownTableRenderer(
    style: CellStyle(barWidth: 8), // shorter bars
  ).render(table));
  print(const HtmlTableRenderer(
    style: CellStyle.html,
    headingLevel: 2,
  ).render(table).split('\n').take(6).join('\n'));
  print('...\n');

  // The same measurements under another metric.
  final perByte = Comparison(
    title: table.title,
    columns: table.columns,
    groups: table.groups,
    metric: nsPerByte,
  );
  print(const TextTableRenderer().render(perByte));

  // JSON, to store or to compare later.
  print(jsonEncode(table.toJson()).substring(0, 80));
}
