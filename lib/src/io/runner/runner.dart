// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Running benchmark programs on several compilers: the [RunStep]s of a
/// [planRun], the [findBenchmarks] discovery, and [runBenchmarks], which
/// executes a plan and reports failures.
library;

import 'dart:convert';
import 'dart:io';

import '../first_benchmark_hint.dart';

part 'discover.dart';
part 'execute.dart';
part 'plan.dart';
