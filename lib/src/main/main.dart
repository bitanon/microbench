// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Benchmark programs and their command line: [runMain], which reads the
/// options of a `main`, the [BenchmarkSettings] it applies, and the usage
/// text and argument helpers behind them.
library;

import 'dart:async';
import 'dart:convert';

import '../core/options.dart';
import '../diff/diff.dart';
import '../platform/platform_stub.dart'
    if (dart.library.io) '../platform/platform_io.dart' as platform;
import 'program_options.dart';
import '../renderer/renderer.dart';
import '../settings.dart';
import '../settings_ext.dart';
import '../suite/suite.dart';
import '../table/table.dart';

part 'args.dart';
part 'parse_settings.dart';
part 'run_main.dart';
