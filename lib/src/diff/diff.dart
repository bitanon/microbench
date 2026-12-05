// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Comparing two runs of the same tables: [BenchmarkDiff], which matches
/// cells by title, group, row and column, and [BenchmarkChange], the verdict
/// for one cell.
library;

import 'dart:collection';

import '../core/deep_equals.dart';
import '../core/format.dart';
import '../core/measurement.dart';
import '../core/stats.dart';
import '../table/table.dart';

part 'benchmark_diff.dart';
part 'change.dart';
