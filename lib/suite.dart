// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Benchmarks declared like `package:test` tests, with [benchmark] and
/// [group], and measured once `main` returns:
///
/// ```dart
/// import 'package:microbench/suite.dart';
///
/// Future<void> main(List<String> args) => runSuite(args, () {
///   group('sum', () {
///     benchmark('loop', () => sumLoop(data));
///     benchmark('fold', () => data.fold<int>(0, (a, b) => a + b));
///   });
/// });
/// ```
///
/// [runSuite] reads options such as `--quick` from the command line.
///
/// This library also exports `package:microbench/microbench.dart`. Its
/// [group] clashes with `package:test`'s; import one of them with a prefix
/// if a file needs both.
library;

import 'src/suite/suite.dart';

export 'microbench.dart';
export 'src/suite/suite.dart';
