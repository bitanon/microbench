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
      expect(formatSize(0), '0B');
      expect(formatSize(1023), '1023B');
      expect(formatSize(1536), '1.5KB');
      expect(formatSize(1 << 20), '1MB');
      expect(formatSize(5 * 1024 * 1024 * 1024), '5GB');
    });

    test('stops at the largest unit', () {
      expect(formatSize(math.pow(1024.0, 9)), '1024YB');
    });

    test('infinity stays readable', () {
      expect(formatSize(double.infinity), 'InfinityB');
    });
  });

  group('formatBitRate', () {
    test('bytes per second as decimal bit units', () {
      expect(formatBitRate(0), '0 bps');
      expect(formatBitRate(12.5), '100 bps');
      expect(formatBitRate(156.25), '1.25 Kbps');
      expect(formatBitRate(125000), '1 Mbps');
    });

    test('rounds values of 100 or more to whole numbers', () {
      expect(formatBitRate(123456), '988 Kbps');
    });

    test('stops at the largest unit', () {
      expect(formatBitRate(1e30), '8000000 Ybps');
    });

    test('infinity stays readable', () {
      expect(formatBitRate(double.infinity), 'Infinity bps');
    });
  });

  group('formatCount', () {
    test('decimal suffixes', () {
      expect(formatCount(999), '999');
      expect(formatCount(1500), '1.5K');
      expect(formatCount(1234567), '1.23M');
    });

    test('stops at the largest unit', () {
      expect(formatCount(1e21), '1000E');
    });

    test('infinity stays readable', () {
      expect(formatCount(double.infinity), 'Infinity');
    });
  });

  group('formatDuration', () {
    test('picks the largest fitting unit', () {
      expect(formatDuration(0.5), '500 ns');
      expect(formatDuration(12), '12 us');
      expect(formatDuration(1500), '1.5 ms');
      expect(formatDuration(2.5e6), '2.5 s');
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
