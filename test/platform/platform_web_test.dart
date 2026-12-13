// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The web platform layer (lib/src/platform/platform_stub.dart), on node and
// wasm. Its native twin is covered in platform_io_test.dart.

@TestOn('!vm')
library;

import 'dart:async';

import 'package:microbench/microbench.dart' hide group;
import 'package:microbench/src/environment.dart';
import 'package:test/test.dart';

import '../utils.dart';

/// Runs [body], returning what it printed.
Future<List<String>> printed(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (_, __, ___, line) => lines.add(line),
    ),
  );
  return lines;
}

void main() {
  group('environment', () {
    test('the runtime is js or wasm', () {
      expect(detectRuntime(), isIn(['js', 'wasm']));
      expect(currentEnvironment()['runtime'], detectRuntime());
    });
  });

  group('trailer', () {
    test('nothing names the machine on the web', () async {
      final out = StringBuffer();
      await BenchmarkSettings(out: out).apply(() => runMain(
            ['--format=md'],
            () =>
                closures('t', {'a': () => 1}, options: BenchmarkOptions.quick),
          ));
      expect(out.toString(), contains('| t | a |'));
      expect(out.toString(), isNot(contains('Measured on')));
    });
  });

  group('--processes', () {
    test('measures in one process, and says so', () async {
      var ran = 0;
      final lines =
          await printed(() => runMain(['--processes=2'], () => ran++));
      expect(ran, 1);
      expect(
          lines,
          contains(
              '--processes needs a native runtime; measuring in one process.'));
    });

    test('the --full default of 3 processes is silent', () async {
      var ran = 0;
      final lines = await printed(() => runMain(['--full'], () => ran++));
      expect(ran, 1);
      expect(lines, isEmpty);
    });
  });
}
