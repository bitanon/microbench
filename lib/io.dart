// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Report files, on platforms with `dart:io` (not the web): stream tables
/// into a file with `ReportFile`, and describe the machine with
/// `describeEnvironment`.
///
/// This library also exports `package:microbench/microbench.dart`.
library;

export 'microbench.dart';
export 'src/cli/report_file.dart' show ReportFile, describeEnvironment;
