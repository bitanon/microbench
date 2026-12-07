// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The web half of `quiet` in utils.dart: output goes through `print`
// there, which `quiet` already catches.

/// Runs [body].
R withoutStdio<R>(R Function() body) => body();
