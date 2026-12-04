// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Starter shown when benchmark discovery finds no programs.
const firstBenchmarkHint = '''
The runner discovers *_benchmark.dart files under benchmark/.
To get started, save this as benchmark/example_benchmark.dart.

import 'package:microbench/suite.dart';

void main() {
  benchmark('join words', () => ['hello', 'world'].join(' '));
}

From the project root, run
  dart run microbench --quick''';
