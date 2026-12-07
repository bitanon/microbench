// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'dart:typed_data';

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

void main() {
  group('deepEquals', () {
    test('lists compare element by element, whatever their type', () {
      expect(deepEquals([1, 2, 3], Uint8List.fromList([1, 2, 3])), isTrue);
      expect(deepEquals([1, 2], [1, 2, 3]), isFalse);
      expect(deepEquals([1, 2], [1, 3]), isFalse);
    });

    test('nested lists', () {
      final a = [
        [1],
        [2],
      ];
      final b = [
        [1],
        [2],
      ];
      expect(deepEquals(a, b), isTrue);
    });

    test('sets ignore order', () {
      expect(deepEquals({1, 2}, {2, 1}), isTrue);
      expect(deepEquals({1, 2}, {1, 3}), isFalse);
    });

    test('maps compare keys and deep values', () {
      expect(
          deepEquals({
            'a': [1],
          }, {
            'a': [1],
          }),
          isTrue);
      expect(deepEquals({'a': 1}, {'a': 2}), isFalse);
      expect(deepEquals({'a': 1}, {'b': 1}), isFalse);
      expect(deepEquals({'a': 1}, {'a': 1, 'b': 2}), isFalse);
    });

    test('other iterables compare element by element', () {
      expect(deepEquals([1, 2].map((x) => x), [1, 2].map((x) => x)), isTrue);
    });

    test('everything else compares with ==', () {
      expect(deepEquals('a', 'a'), isTrue);
      expect(deepEquals(1, 1.0), isTrue);
      expect(deepEquals(null, null), isTrue);
      expect(deepEquals('a', 1), isFalse);
    });
  });
}
