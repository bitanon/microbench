// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// A renderer of your own: CSV, one line per cell, ready for a spreadsheet.
// Registering it in `RunSettings.formats` lets `--format=csv` pick it,
// and `--out=results.csv` picks it from the extension.
//
//   dart run example/custom_renderer_example.dart --out=results.csv

import 'package:microbench/microbench.dart';

class CsvRenderer extends Renderer {
  const CsvRenderer();

  @override
  String header(Comparison table) =>
      'suite,row,column,runtime_us,ops_per_s,best,ratio\n';

  @override
  String suite(Comparison table, ComparisonSuite suite) {
    final out = StringBuffer();
    for (var r = 0; r < suite.rows.length; r++) {
      for (var c = 0; c < table.columns.length; c++) {
        final cell = table.cell(suite, r, c);
        final m = cell.measurement;
        if (m == null) continue; // skipped
        out.writeln([
          suite.name,
          suite.rows[r].name,
          table.columns[c],
          m.runtimeMicros.toStringAsFixed(4),
          m.runsPerSecond.toStringAsFixed(0),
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

Future<void> main(List<String> args) {
  const settings = RunSettings(formats: {'csv': CsvRenderer()});
  return settings.apply(() => microbench(
        args.isEmpty ? ['--quick'] : args,
        // One row per variant, one column per length.
        () => suite('Build a string', () {
          for (final n in [10, 1000]) {
            benchmark('StringBuffer', column: '$n chars', () {
              return (StringBuffer()..writeAll(List.filled(n, 'x'))).toString();
            });
            benchmark('* operator', column: '$n chars', () => 'x' * n);
          }
        }),
      ));
}
