// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import 'package:microbench/io.dart';

const _usage = '''
Compiles a Dart script to a native executable and runs it.

Usage: dart run microbench:exe [--out=DIR] <script.dart> [arguments...]

  --out=DIR    where the executable goes (default: build)
  -h, --help   show this help

Arguments after the script are passed to the compiled program.
''';

Future<void> main(List<String> args) async {
  var outputDir = 'build';
  var i = 0;
  for (; i < args.length && args[i].startsWith('-'); i++) {
    final arg = args[i];
    if (arg == '-h' || arg == '--help') {
      stdout.write(_usage);
      return;
    }
    if (!arg.startsWith('--out=')) {
      stderr.write('Unknown option: $arg\n\n$_usage');
      exitCode = 64;
      return;
    }
    outputDir = arg.substring(6);
  }
  if (i >= args.length) {
    stderr.write(_usage);
    exitCode = 64;
    return;
  }
  exitCode = await compileAndRun(
    args[i],
    arguments: args.sublist(i + 1),
    outputDir: outputDir,
  );
}
