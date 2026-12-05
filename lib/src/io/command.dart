// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// The `microbench` command: [microbenchCommand], which dispatches to
/// `run`, `diff` and `help`, and the usage text of the command.
library;

import 'dart:io';

import '../diff/diff.dart';
import '../main/program_options.dart';
import '../table/table.dart';
import 'first_benchmark_hint.dart';
import 'runner/runner.dart';

part 'command/diff_command.dart';
part 'command/run_command.dart';
part 'command/usage.dart';

/// Runs the `microbench` command with [args] and returns its exit code.
///
/// Without a command name (`diff`, `help` or `run`) first, [args] are those
/// of `run`: `dart run microbench` runs every benchmark.
///
/// Parameters:
/// - [args]: the command line.
/// - [log]: receives every line of output.
Future<int> microbenchCommand(
  List<String> args, {
  void Function(String line) log = print,
}) async {
  final command = args.isEmpty ? '' : args.first;
  if (command == 'help' || command == '--help' || command == '-h') {
    log(microbenchUsage);
    return 0;
  }
  try {
    if (command == 'diff') return _diff(args.sublist(1), log);
    return await _run(command == 'run' ? args.sublist(1) : args, log);
  } on FormatException catch (e) {
    log('microbench: ${e.message}\n\n$microbenchUsage');
    return 64;
  } on ArgumentError catch (e) {
    log('microbench: ${e.message}: ${e.invalidValue}\n\n$microbenchUsage');
    return 64;
  } on FileSystemException catch (e) {
    log('microbench: ${e.message}: ${e.path}');
    if (e.path == 'benchmark' && command != 'diff') log(firstBenchmarkHint);
    return 1;
  }
}
