// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Resolving what a caller and the settings together say a comparison should
/// use. Kept out of `settings.dart` so these helpers are not public API.
library;

import 'core/options.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'renderer/renderer.dart';
import 'settings.dart';

/// Resolution helpers available where the settings are applied, not to
/// users of the package.
extension BenchmarkSettingsResolve on BenchmarkSettings {
  /// Where tables go when no caller gives a sink: [out], else standard
  /// output.
  StringSink get sink => out ?? platform.standardOutput();

  /// The renderer a caller gets when it passes none: the first of [given],
  /// [renderer], and [fallback] that is set.
  TableRenderer rendererOr(TableRenderer? given, TableRenderer fallback) =>
      given ?? renderer ?? fallback;

  /// The timing parameters a caller gets: [given], else [options], else
  /// [BenchmarkOptions.standard].
  BenchmarkOptions optionsOr(BenchmarkOptions? given) =>
      given ?? options ?? BenchmarkOptions.standard;

  /// The filter a caller gets: [given] when set, else the settings' filter.
  RegExp? filterOr(RegExp? given) => given ?? filter;
}
