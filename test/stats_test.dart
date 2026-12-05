// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

void main() {
  group('mannWhitneyP', () {
    // Hand-derived: ranks 1, 2, 3, 4.5, 6.5, 8.5 for [a] give R1 = 25.5 and
    // U1 = 4.5 against a mean of 21; three tied pairs give a tie term of 18;
    // z = 16 / sqrt(3.5 * (14 - 18 / 156)). p = erfc(z / sqrt(2)), from
    // Python's math.erfc.
    test('with ties', () {
      final p = mannWhitneyP(
        [1, 2, 3, 4, 5, 6],
        [4, 5, 6, 7, 8, 9, 10],
      );
      expect(p, closeTo(0.021722119820512305, 1e-6));
    });

    // U1 = 15 - 6 = 9 against a mean of 4.5, variance 9 * 7 / 12.
    test('without ties, either order', () {
      expect(mannWhitneyP([5, 6, 7], [1, 2, 3]),
          closeTo(0.08085559837005228, 1e-6));
      expect(mannWhitneyP([1, 2, 3], [5, 6, 7]),
          closeTo(0.08085559837005228, 1e-6));
    });

    test('identical and all-tied samples are not significant', () {
      // Both are all-tied inputs; they reach the same `z <= 0` branch.
      expect(mannWhitneyP([1, 2, 3, 4], [1, 2, 3, 4]), 1);
      expect(mannWhitneyP([2, 2, 2], [2, 2, 2]), 1);
    });

    test('null with fewer than 3 samples', () {
      expect(mannWhitneyP([1, 2], [1, 2, 3]), isNull);
      expect(mannWhitneyP([1, 2, 3], []), isNull);
    });

    test('well-separated large samples', () {
      final a = [for (var i = 0; i < 50; i++) 100.0 + i % 5];
      final b = [for (var i = 0; i < 50; i++) 110.0 + i % 5];
      expect(mannWhitneyP(a, b), lessThan(1e-10));
    });
  });

  group('deepEquals', () {
    test('lists, including typed data', () {
      expect(deepEquals([1, 2, 3], Uint8List.fromList([1, 2, 3])), isTrue);
      expect(deepEquals([1, 2], [1, 2, 3]), isFalse);
      expect(deepEquals([1, 2], [1, 3]), isFalse);
      expect(
          deepEquals([
            [1],
            [2]
          ], [
            [1],
            [2]
          ]),
          isTrue);
    });
    test('sets', () {
      expect(deepEquals({1, 2}, {2, 1}), isTrue);
      expect(deepEquals({1, 2}, {1, 3}), isFalse);
    });
    test('maps', () {
      expect(
          deepEquals({
            'a': [1]
          }, {
            'a': [1]
          }),
          isTrue);
      expect(deepEquals({'a': 1}, {'a': 2}), isFalse);
      expect(deepEquals({'a': 1}, {'b': 1}), isFalse);
      expect(deepEquals({'a': 1}, {'a': 1, 'b': 2}), isFalse);
    });
    test('other iterables', () {
      expect(deepEquals([1, 2].map((x) => x), [1, 2].map((x) => x)), isTrue);
    });
    test('everything else with ==', () {
      expect(deepEquals('a', 'a'), isTrue);
      expect(deepEquals(1, 1.0), isTrue);
      expect(deepEquals(null, null), isTrue);
      expect(deepEquals('a', 1), isFalse);
    });
  });
}
