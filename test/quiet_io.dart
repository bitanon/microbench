// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The native half of `quiet` in utils.dart: standard output and error
// thrown away.

import 'dart:io';

/// Runs [body] with `stdout` and `stderr` thrown away.
R withoutStdio<R>(R Function() body) =>
    IOOverrides.runZoned(body, stdout: () => _discard, stderr: () => _discard);

final _discard = _Discard();

/// A standard output that writes nothing and is not a terminal.
class _Discard implements Stdout {
  @override
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  void write(Object? object) {}

  @override
  void writeln([Object? object = '']) {}

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}

  @override
  void writeCharCode(int charCode) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
