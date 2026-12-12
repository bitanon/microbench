// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:convert';
import 'dart:io';

import '../environment.dart';

/// How to ask an operating system for its processor's model name: run
/// `executable` with `arguments`, then find the line that starts with `key`
/// and take what follows `separator` on it.
typedef ProcessorProbe = ({
  String executable,
  List<String> arguments,
  String key,
  String separator,
});

/// The [ProcessorProbe]s of each operating system, by its
/// [Platform.operatingSystem], tried in order until one answers. Each takes
/// a few milliseconds.
const processorProbes = <String, List<ProcessorProbe>>{
  'linux': [
    // Names ARM processors too, which /proc/cpuinfo often leaves out.
    (
      executable: 'lscpu',
      arguments: [],
      key: 'Model name',
      separator: ':',
    ),
    // For a system without lscpu.
    (
      executable: 'cat',
      arguments: ['/proc/cpuinfo'],
      key: 'model name',
      separator: ':',
    ),
  ],
  'macos': [
    // Apple silicon and Intel alike. By its full path: /usr/sbin is not
    // always on the PATH.
    (
      executable: '/usr/sbin/sysctl',
      arguments: ['machdep.cpu.brand_string'],
      key: 'machdep.cpu.brand_string',
      separator: ':',
    ),
  ],
  'windows': [
    (
      executable: 'reg',
      arguments: [
        'query',
        r'HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0',
        '/v',
        'ProcessorNameString',
      ],
      key: 'ProcessorNameString',
      separator: 'REG_SZ',
    ),
  ],
};

/// The value of [probe] in [output], what its command printed: the
/// trimmed text after the separator on the first line that starts with its
/// key. `null` when there is no such line or the value is empty.
String? readProbe(ProcessorProbe probe, String output) {
  for (final line in LineSplitter.split(output)) {
    final text = line.trimLeft();
    if (!text.startsWith(probe.key)) continue;
    final at = text.indexOf(probe.separator, probe.key.length);
    if (at < 0) continue;
    final value = text.substring(at + probe.separator.length).trim();
    return value.isEmpty ? null : value;
  }
  return null;
}

/// Runs the command of [probe], in English, and reads its value (see
/// [readProbe]); `null` when the command is missing or fails.
String? runProbe(ProcessorProbe probe) {
  try {
    final result = Process.runSync(probe.executable, probe.arguments,
        environment: const {'LC_ALL': 'C'});
    if (result.exitCode != 0) return null;
    return readProbe(probe, result.stdout as String);
  } on ProcessException {
    return null;
  }
}

/// The first value of [probes] that answers (see [runProbe]); `null` when
/// none does.
String? firstAnswer(List<ProcessorProbe> probes) {
  for (final probe in probes) {
    final value = runProbe(probe);
    if (value != null) return value;
  }
  return null;
}

/// `environmentSummary` with [processor] as the processor's model name;
/// without one when it is `null`.
String summarizeEnvironment(String? processor) =>
    '${processor == null ? '' : '$processor, '}'
    '${Platform.numberOfProcessors} logical processors; '
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}; '
    'Dart ${Platform.version}, ${detectRuntime().toUpperCase()}';

/// The model name of this machine's processor, such as
/// `AMD Ryzen 7 5800X 8-Core Processor`, as its operating system reports
/// it; `null` when it does not. Asked once, on first use.
final String? processorName =
    firstAnswer(processorProbes[Platform.operatingSystem] ?? const []);
