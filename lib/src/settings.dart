// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'comparison.dart';
import 'options.dart';
import 'renderer.dart';

const _key = #microbench.settings;

/// Defaults for every comparison started inside [apply], such as the ones
/// `runMain` reads from the command line.
///
/// `runComparison`, `compare`, `matrix` and the `benchmark` functions use a
/// setting whenever the matching argument is not given.
class BenchmarkSettings {
  /// Creates settings.
  const BenchmarkSettings({
    this.options,
    this.filter,
    this.renderer,
    this.out,
    this.verify = false,
    this.onComparison,
  });

  /// The settings in effect: those of the innermost [apply], or defaults.
  static BenchmarkSettings get current =>
      Zone.current[_key] as BenchmarkSettings? ?? const BenchmarkSettings();

  /// Timing parameters.
  final BenchmarkOptions? options;

  /// Only rows whose `title / group / row` path matches are measured.
  final RegExp? filter;

  /// The output format.
  final TableRenderer? renderer;

  /// Where tables are written.
  final StringSink? out;

  /// Whether to check that the rows of a group return equal results.
  final bool verify;

  /// Called with every finished comparison, for example to save results.
  final void Function(Comparison table)? onComparison;

  /// Whether the row [row] of [group] in a table titled [title] passes the
  /// [filter].
  bool includes(String? title, String group, String row) {
    final f = filter;
    if (f == null) return true;
    return f.hasMatch([if (title != null) title, group, row].join(' / '));
  }

  /// Runs [body] with these settings in effect, and returns its result.
  R apply<R>(R Function() body) => runZoned(body, zoneValues: {_key: this});
}
