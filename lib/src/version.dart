// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// This package's version, as in `pubspec.yaml`; a test keeps them equal.
const packageVersion = '0.10.0';

/// The major and minor parts of [version]: `0.10` for `0.10.2`. Releases
/// that share them read the same options and saved runs.
String majorMinor(String version) => version.split('.').take(2).join('.');
