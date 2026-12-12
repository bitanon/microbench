// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// The processor's model name (lib/src/cli/machine.dart): each probe read
// from its command's real output, the commands run, and this machine's
// answer on every operating system CI runs.

@TestOn('vm')
library;

import 'dart:io';

import 'package:microbench/src/cli/machine.dart';
import 'package:test/test.dart';

ProcessorProbe probeOf(String os, [int index = 0]) =>
    processorProbes[os]![index];

/// A probe of `dart --version`, which prints
/// `Dart SDK version: <Platform.version>` on every operating system.
final ProcessorProbe dartVersion = (
  executable: Platform.resolvedExecutable,
  arguments: ['--version'],
  key: 'Dart SDK version',
  separator: ':',
);

void main() {
  group('readProbe known answers', () {
    // `LC_ALL=C lscpu` on Ubuntu 24.04 (x86_64), its first lines.
    test('lscpu, Linux', () {
      const output = '''
Architecture:                            x86_64
CPU op-mode(s):                          32-bit, 64-bit
Address sizes:                           48 bits physical, 48 bits virtual
Byte Order:                              Little Endian
CPU(s):                                  16
On-line CPU(s) list:                     0-15
Vendor ID:                               AuthenticAMD
Model name:                              AMD Ryzen 7 5800X 8-Core Processor
CPU family:                              25
Model:                                   33
''';
      expect(readProbe(probeOf('linux'), output),
          'AMD Ryzen 7 5800X 8-Core Processor');
    });

    // `cat /proc/cpuinfo` on Ubuntu 24.04 (x86_64), its first lines.
    test('/proc/cpuinfo, Linux', () {
      const output = 'processor\t: 0\n'
          'vendor_id\t: AuthenticAMD\n'
          'cpu family\t: 25\n'
          'model\t\t: 33\n'
          'model name\t: AMD Ryzen 7 5800X 8-Core Processor\n'
          'stepping\t: 0\n';
      expect(readProbe(probeOf('linux', 1), output),
          'AMD Ryzen 7 5800X 8-Core Processor');
    });

    // The fields that arch/arm64/kernel/cpuinfo.c (c_show) prints: no
    // model name, which is why lscpu is asked first.
    test('/proc/cpuinfo on 64-bit ARM has no model name', () {
      const output = 'processor\t: 0\n'
          'BogoMIPS\t: 108.00\n'
          'Features\t: fp asimd evtstrm crc32 cpuid\n'
          'CPU implementer\t: 0x41\n'
          'CPU architecture: 8\n'
          'CPU variant\t: 0x0\n'
          'CPU part\t: 0xd08\n'
          'CPU revision\t: 3\n';
      expect(readProbe(probeOf('linux', 1), output), isNull);
    });

    // sysctl(8) prints each variable as `name: value`.
    test('sysctl, macOS', () {
      expect(
          readProbe(
              probeOf('macos'), 'machdep.cpu.brand_string: Apple M3 Pro\n'),
          'Apple M3 Pro');
    });

    // `reg query HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0 /v
    // ProcessorNameString` on Windows 10: the value keeps trailing spaces.
    test('reg query, Windows', () {
      const output = '\r\n'
          r'HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0'
          '\r\n'
          '    ProcessorNameString    REG_SZ    '
          'AMD Ryzen 7 5800X 8-Core Processor             \r\n'
          '\r\n';
      expect(readProbe(probeOf('windows'), output),
          'AMD Ryzen 7 5800X 8-Core Processor');
    });
  });

  group('readProbe', () {
    final probe = probeOf('linux');

    test('the first matching line wins', () {
      expect(readProbe(probe, 'Model name: Cortex-A55\nModel name: Cortex-A76'),
          'Cortex-A55');
    });

    test('skips a line with the key but no separator', () {
      expect(
          readProbe(probe, 'Model name\nModel name: Cortex-A72'), 'Cortex-A72');
    });

    test('an empty value, or no such line, is null', () {
      expect(readProbe(probe, 'Model name:   \n'), isNull);
      expect(readProbe(probe, 'Vendor ID: ARM\n'), isNull);
      expect(readProbe(probe, ''), isNull);
    });
  });

  group('runProbe', () {
    test('reads what the command printed', () {
      expect(runProbe(dartVersion), Platform.version);
    });

    test('runs the command with LC_ALL=C, so it answers in English', () {
      final ProcessorProbe locale = Platform.isWindows
          ? (
              executable: 'cmd',
              arguments: ['/c', 'set', 'LC_ALL'],
              key: 'LC_ALL',
              separator: '=',
            )
          : (
              executable: 'env',
              arguments: [],
              key: 'LC_ALL',
              separator: '=',
            );
      expect(runProbe(locale), 'C');
    });

    test('a command that fails is null', () {
      expect(
          runProbe((
            executable: Platform.resolvedExecutable,
            arguments: ['--no-such-option'],
            key: 'Dart SDK version',
            separator: ':',
          )),
          isNull);
    });

    test('a missing command is null', () {
      expect(
          runProbe((
            executable: 'microbench-no-such-command',
            arguments: [],
            key: 'x',
            separator: ':',
          )),
          isNull);
    });
  });

  group('firstAnswer', () {
    final missing = (
      executable: 'microbench-no-such-command',
      arguments: <String>[],
      key: 'x',
      separator: ':',
    );

    test('the first probe that answers', () {
      expect(firstAnswer([missing, dartVersion]), Platform.version);
    });

    test('null when none answers', () {
      expect(firstAnswer([missing]), isNull);
      expect(firstAnswer([]), isNull);
    });
  });

  group('summarizeEnvironment', () {
    final rest = '${Platform.numberOfProcessors} logical processors; '
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion}; '
        'Dart ${Platform.version}, JIT';

    test('the processor first, then its logical processors', () {
      expect(summarizeEnvironment('Apple M3 Pro'), 'Apple M3 Pro, $rest');
    });

    test('without a model name, starts with the logical processors', () {
      expect(summarizeEnvironment(null), rest);
    });
  });

  group('processorName', () {
    test('this machine names its processor, on one trimmed line', () {
      final name = processorName;
      expect(name, isNotNull);
      expect(name, isNot(contains('\n')));
      expect(name, name!.trim());
      expect(name, isNotEmpty);
    }, testOn: 'linux || mac-os || windows');

    test('on Linux, lscpu answers, and agrees with /proc/cpuinfo', () {
      final fromLscpu = runProbe(probeOf('linux'));
      expect(fromLscpu, isNotNull);
      // On ARM, /proc/cpuinfo has no model name.
      final fromFile = runProbe(probeOf('linux', 1));
      if (fromFile != null) expect(fromLscpu, fromFile);
    }, testOn: 'linux');
  });
}
