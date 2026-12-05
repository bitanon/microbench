// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'comparison.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderers.dart';
import 'run_main.dart';

const _key = #microbench.settings;

/// Defaults for every comparison started inside [apply]: `runMain` applies
/// the ones it reads from the command line.
///
/// `runComparison`, `compare`, `matrix` and declared `benchmark`s use a
/// setting whenever the matching argument is not given.
final class BenchmarkSettings {
  /// Creates settings.
  const BenchmarkSettings({
    this.options,
    this.filter,
    this.renderer,
    this.formats = const {},
    this.out,
    this.verify = false,
    this.onComparison,
  });

  /// The settings in effect: those of the innermost [apply], or, when the
  /// program has none, those the `microbench` runner passed in the
  /// `MICROBENCH_ARGS` environment variable.
  ///
  /// The second case is what lets a plain `void main()` honor the runner's
  /// options, such as `dart run microbench --quick my_benchmark.dart` or
  /// `MICROBENCH_ARGS=--quick dart run my_benchmark.dart`.
  static BenchmarkSettings get current =>
      Zone.current[_key] as BenchmarkSettings? ?? environmentSettings();

  /// Timing parameters.
  final BenchmarkOptions? options;

  /// Only rows whose `title / group / row` path matches are measured.
  final RegExp? filter;

  /// The output format.
  final TableRenderer? renderer;

  /// Extra names for `--format`, mapped to a renderer of your own. A name
  /// given to `--format`, or found as the extension of `--out`, picks the
  /// matching renderer, so `formats: {'csv': CsvTableRenderer()}` enables
  /// `--format=csv` and `--out=results.csv`. A name may replace a built-in.
  final Map<String, TableRenderer> formats;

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

/// What a comparison falls back to when its caller does not say.
extension SettingsDefaults on BenchmarkSettings {
  /// Where tables go when no caller gives a sink: [out], else the console.
  StringSink get sink => out ?? platform.standardOutput();
}
