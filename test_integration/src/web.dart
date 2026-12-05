import 'dart:async';

import 'package:microbench/microbench.dart';

import 'common.dart';

/// What only the web runtime can show: `detectRuntime`, and the plain
/// `main()` path, where declarations run on their own after `main` returns.
/// On the VM the runner covers the plain path with a child process, and this
/// checks the runtime name.
Future<void> web() async {
  section('Web');
  final runtime = detectRuntime();
  show('detectRuntime', runtime);
  check('runtime name', const ['jit', 'aot', 'js', 'wasm'].contains(runtime),
      true);
  if (isVm) return;

  // A declaration outside runMain is measured by a timer once main
  // returns. The settings zone reaches that timer, so the table goes to a
  // sink, and the benchmark's run() counts how often it ran.
  var ran = 0;
  await BenchmarkSettings(out: StringBuffer()).apply(() {
    group('Timer', () {
      benchmark('t', () => ++ran);
    });
  });
  check('plain main has not run yet', ran, 0);
  await Future<void>.delayed(const Duration(milliseconds: 500));
  checkThat('plain main measured its benchmark', ran > 0, ran);
}
