// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:io';

import 'package:microbench/src/cli/command.dart';

Future<void> main(List<String> args) async {
  exitCode = await microbenchCommand(args);
}
