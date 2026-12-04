// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import 'package:microbench/io.dart';

const _usage = '''
Embeds a file between two marker lines of another file.

Usage: dart run microbench:embed [options]

  --source=FILE   file to embed            (default: BENCHMARK.md)
  --target=FILE   file to update           (default: README.md)
  --start=LINE    start marker line        (default: <!-- file: SOURCE -->)
  --end=LINE      end marker line          (default: <!-- end SOURCE -->)
  -h, --help      show this help
''';

void main(List<String> args) {
  final options = <String, String>{};
  for (final arg in args) {
    if (arg == '-h' || arg == '--help') {
      stdout.write(_usage);
      return;
    }
    final eq = arg.indexOf('=');
    final key = eq < 0 ? arg : arg.substring(0, eq);
    if (eq < 0 ||
        !const ['--source', '--target', '--start', '--end'].contains(key)) {
      stderr.write('Unknown argument: $arg\n\n$_usage');
      exitCode = 64;
      return;
    }
    options[key] = arg.substring(eq + 1);
  }

  final source = options['--source'] ?? 'BENCHMARK.md';
  final target = options['--target'] ?? 'README.md';
  try {
    final changed = embedFile(
      source: source,
      target: target,
      startMarker: options['--start'],
      endMarker: options['--end'],
    );
    stdout.writeln(changed
        ? 'embed: updated $target from $source'
        : 'embed: $target is already up to date');
  } on FileSystemException catch (e) {
    stderr.writeln('embed: ${e.message}: ${e.path}');
    exitCode = 1;
  } on FormatException catch (e) {
    stderr.writeln('embed: ${e.message}');
    exitCode = 1;
  }
}
