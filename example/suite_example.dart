// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Benchmarks declared like tests, in a plain `main`: suites, nested suites,
// untimed setup hooks, `consume`, throughput from `size`, and one row over
// several inputs with `column`.
//
//   dart run microbench example/suite_example.dart --quick --verify
//   dart run example/suite_example.dart          # default timing

import 'dart:convert';

import 'package:microbench/microbench.dart';

void main() {
  final text = 'microbench ' * 100; // 1100 ASCII chars
  late List<int> bytes;

  suite('UTF-8', () {
    // Nested suites join their names: "UTF-8 encode".
    suite('encode', () {
      // `size` is the bytes handled per run, so the table shows throughput.
      benchmark('utf8.encode', () => utf8.encode(text), size: text.length);
      benchmark('codeUnits', () => text.codeUnits.toList(), size: text.length);
    });

    suite('decode', () {
      // `setupAll` runs once, before the suite's first benchmark, untimed:
      // the input is not measured.
      setupAll(() => bytes = utf8.encode(text));
      benchmark('utf8.decode', () => utf8.decode(bytes), size: text.length);
      benchmark(
        'String.fromCharCodes',
        () => String.fromCharCodes(bytes),
        size: text.length,
      );
    });
  });

  // `setup` and `teardown` run around each benchmark of the suite, untimed,
  // like `package:test`'s hooks. `consume` keeps what a loop produces, which
  // `run` cannot return, so the compiler cannot drop the loop.
  suite('Iterate 100k items', () {
    List<int>? list;
    setup(() => list = List.generate(100000, (i) => i));
    teardown(() => list = null);
    benchmark('forEach', () => list!.forEach(consume));
    benchmark('for-in', () {
      for (final i in list!) {
        consume(i);
      }
      return null;
    });
  });

  // One row per variant, one column per input: declare a run for each
  // column in a loop. Rows are matched by name.
  suite('Sum a list', () {
    for (final n in [16, 1024]) {
      final list = List.generate(n, (i) => i);
      benchmark('for loop', column: '$n items', () {
        var sum = 0;
        for (var i = 0; i < list.length; i++) {
          sum += list[i];
        }
        return sum;
      });
      benchmark('fold', column: '$n items', () {
        return list.fold<int>(0, (a, b) => a + b);
      });
    }
  });
}
