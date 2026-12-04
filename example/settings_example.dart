// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// `BenchmarkSettings`: configure every comparison in a block from code,
// without command-line options, and collect the tables as they finish.
//
//   dart run example/settings_example.dart

import 'package:microbench/microbench.dart';

Future<void> main() async {
  final tables = <Comparison>[];

  await BenchmarkSettings(
    options: BenchmarkOptions.quick,
    filter: RegExp(r'/ (join|\* operator)$'), // "title / group / row"
    renderer: const MarkdownTableRenderer(),
    verify: true,
    onComparison: tables.add,
  ).apply(() async {
    final words = List.filled(100, 'word');
    await compare('Join', {
      'StringBuffer': () => (StringBuffer()..writeAll(words)).toString(),
      'join': () => words.join(),
    });
    await compare('Repeat', {
      'loop': () {
        var s = '';
        for (var i = 0; i < 100; i++) {
          s += 'x';
        }
        return s;
      },
      '* operator': () => 'x' * 100,
    });
  });

  print('Collected ${tables.length} tables; '
      'rows kept: ${[
    for (final t in tables)
      for (final g in t.groups)
        for (final r in g.rows) r.name
  ]}');
}
