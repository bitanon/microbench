import 'dart:async';

import 'package:microbench/microbench.dart';

// Shared inputs and the print/check helpers of the integration test.

/// Whether the program runs on the VM, where `dart:io` exists.
const isVm = bool.fromEnvironment('dart.library.io');

/// Hundreds of microseconds: one batch of most runs, several of the fast
/// ones. Short enough that the whole test takes a few seconds.
const opts = BenchmarkOptions(
  warmup: Duration(milliseconds: 10),
  duration: Duration(milliseconds: 200),
  batchTarget: Duration(milliseconds: 5),
  minBatch: 3,
);

/// 1000 units per run.
const size = 1000;

final failures = <String>[];

/// Prints [value] under [label], shortened to one line.
void show(String label, Object? value) {
  final text = '$value'.replaceAll('\n', r'\n');
  final short = text.length <= 140 ? text : '${text.substring(0, 137)}...';
  print('$label => $short');
}

/// Prints [actual] and records a failure unless it deep-equals [expected],
/// so lists and maps compare element by element.
void check(String label, Object? actual, Object? expected) {
  final ok = deepEquals(actual, expected);
  print('$label => $actual${ok ? '' : '  [MISMATCH: expected $expected]'}');
  if (!ok) failures.add(label);
}

/// Prints [detail] (or [condition]) and records a failure unless [condition]
/// holds.
void checkThat(String label, bool condition, [Object? detail]) {
  print('$label => ${detail ?? condition}'
      '${condition ? '' : '  [MISMATCH]'}');
  if (!condition) failures.add(label);
}

void section(String title) {
  print('');
  print('---------- $title ----------');
}

/// Throws if any check failed.
Future<void> finish() async {
  print('');
  if (failures.isNotEmpty) {
    throw StateError('${failures.length} checks failed: $failures');
  }
  print('All checks passed.');
}
