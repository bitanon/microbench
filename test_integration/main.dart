import 'package:microbench/microbench.dart';

import 'src/api.dart';
import 'src/benchmarks.dart';
import 'src/common.dart';
import 'src/comparison.dart';
import 'src/extending.dart';
import 'src/runner.dart';
import 'src/settings.dart';
import 'src/suite.dart' as decl;
import 'src/web.dart';

// A public-API smoke test: every entry point of the package is called the way
// a user's benchmark program, script or test would call it, on the VM and on
// the web. Values that depend on timing are checked for sign and shape;
// everything else is checked exactly, and the run throws at the end if any
// check failed.

Future<void> main() async {
  show('runtime', detectRuntime());
  show('environment', currentEnvironment());

  // Pure values.
  formats();
  metrics();
  measurementsAndStats();
  options();
  valueHelpers();
  rendererStyles();

  // Measuring.
  await benchmarks();
  await comparisons();
  await settings();
  await decl.suites();
  await web();
  await extending();

  // Processes and files, which the web has none of.
  if (isVm) await runner();

  await finish();
}
