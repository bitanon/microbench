// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// A renderer of your own: CSV, one line per cell, ready for a spreadsheet.
//
//   dart run example/custom_renderer_example.dart --out=results.csv

import 'package:microbench/microbench.dart';

class CsvTableRenderer extends TableRenderer {
  const CsvTableRenderer();

  @override
  String header(Comparison table) =>
      'group,row,column,median_us,ops_per_s,best,ratio\n';

  @override
  String group(Comparison table, ComparisonGroup group) {
    final out = StringBuffer();
    for (var r = 0; r < group.rows.length; r++) {
      for (var c = 0; c < table.columns.length; c++) {
        final cell = table.cell(group, r, c);
        final m = cell.measurement;
        if (m == null) continue; // skipped
        out.writeln([
          group.name,
          group.rows[r].name,
          table.columns[c],
          m.runtimeMicros.toStringAsFixed(4),
          m.rate.toStringAsFixed(0),
          cell.isBest,
          cell.ratio?.toStringAsFixed(3) ?? '',
        ].join(','));
      }
    }
    return out.toString();
  }

  @override
  String footer(Comparison table) => '';
}

Future<void> main(List<String> args) => runMain(
      args.isEmpty ? ['--quick'] : args,
      () => matrix<int>(
        'Build a string',
        cases: [10, 1000],
        renderer: const CsvTableRenderer(),
        variants: {
          'StringBuffer': (n) =>
              (StringBuffer()..writeAll(List.filled(n, 'x'))).toString(),
          '* operator': (n) => 'x' * n,
        },
      ),
    );
