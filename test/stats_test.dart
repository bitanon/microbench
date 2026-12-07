// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

void main() {
  group('mannWhitneyP known answers', () {
    // Hand-derived: ranks 1, 2, 3, 4.5, 6.5, 8.5 for the first sample give
    // R1 = 25.5 and U1 = 4.5 against a mean of 21; three tied pairs give a
    // tie term of 18; z = 16 / sqrt(3.5 * (14 - 18 / 156)).
    // p = erfc(z / sqrt(2)), from Python's math.erfc.
    test('with ties', () {
      final p = mannWhitneyP(
        [1, 2, 3, 4, 5, 6],
        [4, 5, 6, 7, 8, 9, 10],
      );
      expect(p, closeTo(0.021722119820512305, 1e-6));
    });

    // U1 = 15 - 6 = 9 against a mean of 4.5, variance 9 * 7 / 12; Python's
    // math.erfc as above.
    test('without ties, the same p in either order', () {
      expect(mannWhitneyP([5, 6, 7], [1, 2, 3]),
          closeTo(0.08085559837005228, 1e-6));
      expect(mannWhitneyP([1, 2, 3], [5, 6, 7]),
          closeTo(0.08085559837005228, 1e-6));
    });

    test('well-separated large samples are very significant', () {
      final a = [for (var i = 0; i < 50; i++) 100.0 + i % 5];
      final b = [for (var i = 0; i < 50; i++) 110.0 + i % 5];
      expect(mannWhitneyP(a, b), lessThan(1e-10));
    });
  });

  group('mannWhitneyP rare branches', () {
    test('identical and all-tied samples give p = 1', () {
      // Both reach the same `z <= 0` branch.
      expect(mannWhitneyP([1, 2, 3, 4], [1, 2, 3, 4]), 1);
      expect(mannWhitneyP([2, 2, 2], [2, 2, 2]), 1);
    });

    test('fewer than 3 samples on either side give null', () {
      expect(mannWhitneyP([1, 2], [1, 2, 3]), isNull);
      expect(mannWhitneyP([1, 2, 3], []), isNull);
    });
  });
}
