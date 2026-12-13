// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  // 2 us per run over 1000 bytes: 500k runs/s, 500 MB/s (4 Gbit/s), 2 ns
  // per byte.
  final m = fixed(2, size: 1000);

  group('Metric known answers', () {
    test('throughput scores and formats bytes per second', () {
      expect(Metric.throughput.name, 'Throughput');
      expect(Metric.throughput.score(m), 5e8);
      expect(Metric.throughput.format(m), '500 MB/s');
    });

    test('rate scores runs per second', () {
      expect(Metric.rate.name, 'Rate');
      expect(Metric.rate.score(m), 5e5);
      expect(Metric.rate.format(m), '500 kops/s');
    });

    test('runtime formats the time and scores shorter times higher', () {
      expect(Metric.runtime.name, 'Runtime');
      expect(Metric.runtime.format(m), '2 µs');
      expect(
          Metric.runtime.score(fixed(1)), greaterThan(Metric.runtime.score(m)));
    });

    test('perSecond counts units of the size per second', () {
      final chars = Metric.perSecond('chars');
      expect(chars.name, 'chars/s');
      expect(chars.score(m), 5e8);
      expect(chars.format(m), '500 Mchars/s');
    });

    test('timePer gives the time of one unit, 3 significant digits', () {
      final perByte = Metric.timePer('B');
      expect(perByte.name, 'Time per B');
      expect(perByte.format(m), '2 ns/B');
      expect(perByte.format(fixed(1.17171, size: 1000)), '1.17 ns/B');
      final perItem = Metric.timePer('item');
      expect(perItem.format(fixed(1500, size: 1000)), '1.5 µs/item');
      expect(perItem.format(fixed(12.3456, size: 1)), '12.3 µs/item');
    });

    test('timePer scores a shorter time per unit higher', () {
      final perByte = Metric.timePer('B');
      expect(perByte.score(m), 5e8);
      expect(perByte.score(fixed(1, size: 1000)), greaterThan(5e8));
    });
  });

  group('Metric.inUnits', () {
    test('throughput in each byte unit, same name and score', () {
      final bits = Metric.throughput.inUnits(bytes: ByteUnits.bits);
      expect(bits.format(m), '4 Gbit/s');
      // 5e8 / 1048576 = 476.84, rounded.
      final iec = Metric.throughput.inUnits(bytes: ByteUnits.iec);
      expect(iec.format(m), '477 MiB/s');
      for (final variant in [bits, iec]) {
        expect(variant.name, 'Throughput');
        expect(variant.score(m), 5e8);
      }
      expect(bits.inUnits(bytes: ByteUnits.si), same(Metric.throughput));
    });

    test('throughput keeps its units when none are given', () {
      expect(Metric.throughput.inUnits(), same(Metric.throughput));
      expect(Metric.throughput.inUnits(time: TimeUnit.ns),
          same(Metric.throughput));
      final bits = Metric.throughput.inUnits(bytes: ByteUnits.bits);
      expect(bits.inUnits(time: TimeUnit.ns), same(bits));
    });

    test('runtime in a time unit, and back', () {
      final ns = Metric.runtime.inUnits(time: TimeUnit.ns);
      expect(ns.name, 'Runtime');
      expect(ns.format(m), '2000 ns');
      expect(ns.score(m), Metric.runtime.score(m));
      expect(ns.inUnits(time: TimeUnit.ns), same(ns));
      expect(ns.inUnits(bytes: ByteUnits.bits), same(ns));
      expect(ns.inUnits(time: TimeUnit.auto), same(Metric.runtime));
      expect(Metric.runtime.inUnits(time: TimeUnit.auto), same(Metric.runtime));
    });

    test('timePer in a time unit, and back', () {
      final us = Metric.timePer('B').inUnits(time: TimeUnit.us);
      expect(us.name, 'Time per B');
      expect(us.format(m), '0.002 µs/B');
      expect(us.inUnits(time: TimeUnit.auto).format(m), '2 ns/B');
    });

    test('returns any other metric unchanged', () {
      final chars = Metric.perSecond('chars');
      final own = Metric(name: 'own', score: (m) => 1, format: (m) => 'x');
      for (final metric in [Metric.rate, chars, own]) {
        expect(metric.inUnits(bytes: ByteUnits.bits, time: TimeUnit.ns),
            same(metric));
      }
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

    test('rebuilds a timePer metric from its name', () {
      final perByte = Metric.byName('Time per B')!;
      expect(perByte.name, 'Time per B');
      expect(perByte.format(m), '2 ns/B');
    });

    test('returns null for an unknown name', () {
      expect(Metric.byName('other'), isNull);
    });
  });
}
