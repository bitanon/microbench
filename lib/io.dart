// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// File and process helpers for benchmark reports, on platforms with
/// `dart:io` (not the web): stream a report into a file, embed it in a
/// README, and compile and run a benchmark as a native executable.
///
/// This library also exports `package:microbench/microbench.dart`.
library;

export 'microbench.dart';
export 'src/io/compile.dart';
export 'src/io/embed.dart';
export 'src/io/report_file.dart';
