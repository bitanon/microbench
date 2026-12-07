// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart' hide group;
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  // 2 us per run over 1000 bytes: 500K runs/s, 500M bytes/s, 4 Gbps.
  final m = fixed(2, size: 1000);

  group('Metric known answers', () {
    test('throughput scores bytes per second and formats bits', () {
      expect(Metric.throughput.name, 'Throughput');
      expect(Metric.throughput.score(m), 5e8);
      expect(Metric.throughput.format(m), '4 Gbps');
    });

    test('rate scores runs per second', () {
      expect(Metric.rate.name, 'Rate');
      expect(Metric.rate.score(m), 5e5);
      expect(Metric.rate.format(m), '500K ops/s');
    });

    test('runtime formats the time and scores shorter times higher', () {
      expect(Metric.runtime.name, 'Runtime');
      expect(Metric.runtime.format(m), '2 us');
      expect(
          Metric.runtime.score(fixed(1)), greaterThan(Metric.runtime.score(m)));
    });

    test('perSecond counts units of the size per second', () {
      final chars = Metric.perSecond('chars');
      expect(chars.name, 'chars/s');
      expect(chars.score(m), 5e8);
      expect(chars.format(m), '500M chars/s');
    });
  });

  group('Metric.byName', () {
    test('finds the built-in metrics', () {
      expect(Metric.byName('Throughput'), same(Metric.throughput));
      expect(Metric.byName('Rate'), same(Metric.rate));
      expect(Metric.byName('Runtime'), same(Metric.runtime));
    });

    test('rebuilds a perSecond metric from its name', () {
      expect(Metric.byName('items/s')!.name, 'items/s');
    });

    test('returns null for an unknown name', () {
      expect(Metric.byName('other'), isNull);
    });
  });
}
