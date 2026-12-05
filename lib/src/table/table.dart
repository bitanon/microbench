// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Comparison tables: the [Comparison], [ComparisonGroup] and
/// [ComparisonRow] models, the per-cell ranking in [ComparisonCell], and
/// [runComparison], which measures the benchmarks and fills a table in.
library;

import 'dart:convert';

import '../bench/bench.dart';
import '../core/environment.dart';
import '../core/format.dart';
import '../core/measurement.dart';
import '../core/metric.dart';
import '../core/options.dart';
import '../core/stats.dart';
import '../renderer/renderer.dart';
import '../settings.dart';
import '../settings_ext.dart';
part 'cell.dart';
part 'comparison.dart';
part 'groups.dart';
part 'json.dart';
part 'run.dart';
