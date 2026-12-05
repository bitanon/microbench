// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// File and process helpers for benchmark reports, on platforms with
/// `dart:io` (not the web): stream a report into a file, embed it in a
/// README, run benchmark programs on several compilers, and run the
/// `microbench` command.
///
/// This library also exports `package:microbench/microbench.dart`.
library;

export 'microbench.dart';
export 'src/io/command.dart';
export 'src/io/compile.dart';
export 'src/io/embed.dart';
export 'src/io/report_file.dart';
export 'src/io/runner/runner.dart';
