// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Benchmarks declared like tests, in a plain `main`: groups, nested groups,
// untimed setup, throughput from `size`, and one row over several inputs
// with `column`.
//
//   dart run microbench example/suite_example.dart --quick --verify
//   dart run example/suite_example.dart          # default timing

import 'dart:convert';

import 'package:microbench/microbench.dart';

void main() {
  final text = 'microbench ' * 100; // 1100 ASCII chars
  late List<int> bytes;

  group('UTF-8', () {
    // Nested groups join their names: "UTF-8 encode".
    group('encode', () {
      // `size` is the bytes handled per run, so the table shows throughput.
      benchmark('utf8.encode', () => utf8.encode(text), size: text.length);
      benchmark('codeUnits', () => text.codeUnits.toList(), size: text.length);
    });

    group('decode', () {
      // `setup` runs once, before timing: the input is not measured.
      benchmark(
        'utf8.decode',
        () => utf8.decode(bytes),
        size: text.length,
        setup: () => bytes = utf8.encode(text),
      );
      benchmark(
        'String.fromCharCodes',
        () => String.fromCharCodes(bytes),
        size: text.length,
        setup: () => bytes = utf8.encode(text),
      );
    });
  });

  // One row per variant, one column per input: declare a run for each
  // column in a loop. Rows are matched by name.
  group('Sum a list', () {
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
