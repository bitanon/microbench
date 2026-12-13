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
  samples: 6,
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
  final ok = _deepEquals(actual, expected);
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

/// Whether [a] and [b] are equal, lists (typed data too), sets and maps
/// element by element.
bool _deepEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    return a.length == b.length && a.containsAll(b);
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}
