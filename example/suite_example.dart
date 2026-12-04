// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Benchmarks declared like tests, in a plain `main`: groups, nested groups,
// untimed setup, and throughput from `size`.
//
//   dart run microbench example/suite_example.dart -- --quick --verify
//   dart run example/suite_example.dart          # default timing

import 'dart:convert';

import 'package:microbench/suite.dart';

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
}
