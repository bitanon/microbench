// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:math' as math;

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

void main() {
  group('formatDecimal', () {
    test('drops trailing zeros and the point', () {
      expect(formatDecimal(1.5), '1.5');
      expect(formatDecimal(2.0), '2');
      expect(formatDecimal(100), '100');
      expect(formatDecimal(0), '0');
    });

    test('rounds to the precision, 2 by default', () {
      expect(formatDecimal(3.14159), '3.14');
      expect(formatDecimal(3.14159, 3), '3.142');
      expect(formatDecimal(7.4, 0), '7');
    });

    test('passes non-finite values through', () {
      expect(formatDecimal(double.infinity), 'Infinity');
    });
  });

  group('formatSize', () {
    test('binary units', () {
      expect(formatSize(0), '0 B');
      expect(formatSize(1023), '1023 B');
      expect(formatSize(1536), '1.5 KiB');
      expect(formatSize(1 << 20), '1 MiB');
      expect(formatSize(5 * 1024 * 1024 * 1024), '5 GiB');
    });

    test('3 significant digits', () {
      expect(formatSize(133575803), '127 MiB');
      expect(formatSize(12345), '12.1 KiB');
      expect(formatSize(1234), '1.21 KiB');
    });

    test('stops at the largest unit', () {
      expect(formatSize(math.pow(1024.0, 9)), '1024 YiB');
    });

    test('infinity stays readable', () {
      expect(formatSize(double.infinity), 'Infinity B');
    });
  });

  group('formatByteRate', () {
    test('bytes per second in powers of 1000 by default', () {
      expect(formatByteRate(0), '0 B/s');
      expect(formatByteRate(12.5), '12.5 B/s');
      expect(formatByteRate(1500), '1.5 kB/s');
      expect(formatByteRate(125000), '125 kB/s');
      expect(formatByteRate(852e6), '852 MB/s');
      expect(formatByteRate(125000, ByteUnits.si), '125 kB/s');
    });

    test('iec: powers of 1024', () {
      expect(formatByteRate(1536, ByteUnits.iec), '1.5 KiB/s');
      // 125000 / 1024 = 122.07, rounded.
      expect(formatByteRate(125000, ByteUnits.iec), '122 KiB/s');
      // 852e6 / 1048576 = 812.53, rounded.
      expect(formatByteRate(852e6, ByteUnits.iec), '813 MiB/s');
    });

    test('bits: the numbers microbench 0.9 printed, in standard symbols', () {
      // 0.9 printed 0 bps, 100 bps, 1.25 Kbps, 1 Mbps and 988 Kbps.
      expect(formatByteRate(0, ByteUnits.bits), '0 bit/s');
      expect(formatByteRate(12.5, ByteUnits.bits), '100 bit/s');
      expect(formatByteRate(156.25, ByteUnits.bits), '1.25 kbit/s');
      expect(formatByteRate(125000, ByteUnits.bits), '1 Mbit/s');
      expect(formatByteRate(123456, ByteUnits.bits), '988 kbit/s');
    });

    test('3 significant digits', () {
      expect(formatByteRate(156.25), '156 B/s');
      expect(formatByteRate(123456), '123 kB/s');
      expect(formatByteRate(22470000), '22.5 MB/s');
      expect(formatByteRate(85890000), '85.9 MB/s');
      expect(formatByteRate(6.8234e6), '6.82 MB/s');
      expect(formatByteRate(99.96e6), '100 MB/s');
      expect(formatByteRate(0.5), '0.5 B/s');
      // 0.9 printed 22.47 Mbps.
      expect(formatByteRate(2808750, ByteUnits.bits), '22.5 Mbit/s');
    });

    test('stops at the largest unit', () {
      expect(formatByteRate(1e30), '1000000 YB/s');
      expect(formatByteRate(math.pow(1024.0, 9), ByteUnits.iec), '1024 YiB/s');
      expect(formatByteRate(1e30, ByteUnits.bits), '8000000 Ybit/s');
    });

    test('infinity stays readable', () {
      expect(formatByteRate(double.infinity), 'Infinity B/s');
      expect(formatByteRate(double.infinity, ByteUnits.bits), 'Infinity bit/s');
    });
  });

  group('formatCount', () {
    test('decimal prefixes, lowercase k', () {
      expect(formatCount(999), '999');
      expect(formatCount(1500), '1.5k');
      expect(formatCount(1234567), '1.23M');
    });

    test('3 significant digits', () {
      expect(formatCount(22470), '22.5k');
      expect(formatCount(123456), '123k');
      expect(formatCount(12.345), '12.3');
      expect(formatCount(0.012345), '0.0123');
    });

    test('a unit takes the prefix after a space', () {
      expect(formatCount(8570, 'ops/s'), '8.57 kops/s');
      expect(formatCount(857, 'ops/s'), '857 ops/s');
      expect(formatCount(1.2e6, 'chars/s'), '1.2 Mchars/s');
    });

    test('stops at the largest unit', () {
      expect(formatCount(1e21), '1Z');
      expect(formatCount(1e27), '1000Y');
    });

    test('infinity stays readable', () {
      expect(formatCount(double.infinity), 'Infinity');
    });
  });

  group('formatDuration', () {
    test('picks the largest fitting unit', () {
      expect(formatDuration(0), '0 ns');
      expect(formatDuration(0.5), '500 ns');
      expect(formatDuration(12), '12 µs');
      expect(formatDuration(117.554), '117.55 µs');
      expect(formatDuration(1500), '1.5 ms');
      expect(formatDuration(2.5e6), '2.5 s');
      expect(formatDuration(1500, TimeUnit.auto), '1.5 ms');
    });

    test('below 1 ns, 3 significant digits', () {
      expect(formatDuration(0.000385), '0.385 ns');
    });

    test('a given unit', () {
      expect(formatDuration(1500, TimeUnit.us), '1500 µs');
      expect(formatDuration(1.2345, TimeUnit.ns), '1234.5 ns');
      expect(formatDuration(2.5e6, TimeUnit.ms), '2500 ms');
      expect(formatDuration(0, TimeUnit.ms), '0 ms');
    });

    test('a given unit keeps 3 significant digits below 1', () {
      expect(formatDuration(1500, TimeUnit.s), '0.0015 s');
      expect(formatDuration(12.3456, TimeUnit.s), '0.0000123 s');
      expect(formatDuration(0.5, TimeUnit.ms), '0.0005 ms');
    });
  });

  group('formatRatio', () {
    test('says faster or slower by the ratio of the scores', () {
      expect(formatRatio(3, 1), '3x faster');
      expect(formatRatio(1, 4), '4x slower');
    });

    test('wraps the text in the given brackets', () {
      expect(formatRatio(3, 2, '(', ')'), '(1.5x faster)');
    });

    test('shows 1x when equal to two decimals', () {
      expect(formatRatio(1, 1), '1x faster');
      expect(formatRatio(1.001, 1), '1x faster');
      expect(formatRatio(1, 1.001), '1x slower');
    });

    test('is empty when a score is not positive', () {
      expect(formatRatio(0, 1), '');
      expect(formatRatio(1, 0), '');
    });
  });
}
