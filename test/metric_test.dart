// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'package:microbench/microbench.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  final m = fixed(2, size: 1000); // 500K runs/s, 500M bytes/s

  test('throughput', () {
    expect(Metric.throughput.name, 'Throughput');
    expect(Metric.throughput.score(m), 5e8);
    expect(Metric.throughput.format(m), '4 Gbps');
  });

  test('rate', () {
    expect(Metric.rate.name, 'Rate');
    expect(Metric.rate.score(m), 5e5);
    expect(Metric.rate.format(m), '500K ops/s');
  });

  test('runtime scores shorter times higher', () {
    expect(Metric.runtime.name, 'Runtime');
    expect(Metric.runtime.format(m), '2 us');
    expect(
        Metric.runtime.score(fixed(1)), greaterThan(Metric.runtime.score(m)));
  });

  test('perSecond', () {
    final chars = Metric.perSecond('chars');
    expect(chars.name, 'chars/s');
    expect(chars.score(m), 5e8);
    expect(chars.format(m), '500M chars/s');
  });
}
