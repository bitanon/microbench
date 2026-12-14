// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:async';

import 'comparison.dart';
import 'format.dart';
import 'options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderers.dart';
import 'run_main.dart';

const _key = #microbench.settings;

/// Defaults for every comparison started inside [apply]: `microbench` applies
/// the ones it reads from the command line.
///
/// `compareTable` and declared `benchmark`s use a setting whenever the
/// matching argument is not given.
///
/// {@category Measuring}
final class RunSettings {
  /// Creates settings.
  const RunSettings({
    this.options,
    this.filter,
    this.renderer,
    this.formats = const {},
    this.out,
    this.verify = false,
    this.units,
    this.timeUnit,
    this.onComparison,
  });

  /// The settings in effect: those of the innermost [apply], or, when the
  /// program has none, those the `microbench` runner passed in the
  /// `MICROBENCH_ARGS` environment variable.
  ///
  /// The second case is what lets a plain `void main()` honor the runner's
  /// options, such as `dart run microbench --quick my_benchmark.dart` or
  /// `MICROBENCH_ARGS=--quick dart run my_benchmark.dart`.
  static RunSettings get current =>
      Zone.current[_key] as RunSettings? ?? environmentSettings();

  /// Timing parameters.
  final MeasureOptions? options;

  /// Only rows whose `title / suite / row` path matches are measured.
  final RegExp? filter;

  /// The output format.
  final Renderer? renderer;

  /// Extra names for `--format`, mapped to a renderer of your own. A name
  /// given to `--format`, or found as the extension of `--out`, picks the
  /// matching renderer, so `formats: {'tsv': TsvRenderer()}` enables
  /// `--format=tsv` and `--out=results.tsv`. A name may replace a built-in.
  final Map<String, Renderer> formats;

  /// Where tables are written.
  final StringSink? out;

  /// Whether to check that the rows of a suite return equal results.
  final bool verify;

  /// The units tables write byte rates in, through `Metric.inUnits`; the
  /// metric's own when `null` (powers of 1000 for `Metric.throughput`).
  /// Saved runs keep bytes per second whatever this is.
  final ByteUnits? units;

  /// The unit tables write times in, through `Metric.inUnits`; the
  /// metric's own when `null` (the largest that fits, by default). Saved
  /// runs keep microseconds whatever this is.
  final TimeUnit? timeUnit;

  /// Called with every finished comparison, for example to save results.
  final void Function(Comparison table)? onComparison;

  /// Whether the row [row] of [suite] in a table titled [title] passes the
  /// [filter].
  bool includes(String? title, String suite, String row) {
    final f = filter;
    if (f == null) return true;
    return f.hasMatch(rowPath(title, suite, row));
  }

  /// Runs [body] with these settings in effect, and returns its result.
  R apply<R>(R Function() body) => runZoned(body, zoneValues: {_key: this});
}

/// The `title / suite / row` path of the row [row] of [suite] in a table
/// titled [title], which `--filter` matches and `--list` prints.
String rowPath(String? title, String suite, String row) =>
    [if (title != null) title, suite, row].join(' / ');

/// What a comparison falls back to when its caller does not say.
extension SettingsDefaults on RunSettings {
  /// Where tables go when no caller gives a sink: [out], else the console.
  StringSink get sink => out ?? platform.standardOutput();
}
