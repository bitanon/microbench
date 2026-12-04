// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// `matrix`: every variant on every input, one column per input. Shows how
// a ranking can flip as the input grows.
//
//   dart run example/matrix_example.dart --format=md

import 'package:microbench/microbench.dart';

List<int> insertionSort(List<int> list) {
  for (var i = 1; i < list.length; i++) {
    final x = list[i];
    var j = i - 1;
    while (j >= 0 && list[j] > x) {
      list[j + 1] = list[j];
      j--;
    }
    list[j + 1] = x;
  }
  return list;
}

/// [n] numbers in a fixed, shuffled order.
List<int> shuffled(int n) => [for (var i = 0; i < n; i++) (i * 7919) % n];

Future<void> main(List<String> args) => runMain(
      args.isEmpty ? ['--quick'] : args,
      () => matrix<List<int>>(
        'Sort',
        cases: [shuffled(8), shuffled(64), shuffled(1024)],
        label: (list) => '${list.length} items',
        // Items per run, shown as items per second.
        size: (list) => list.length,
        metric: Metric.perSecond('items'),
        verify: true, // both must sort the same way
        variants: {
          'List.sort': (list) => List.of(list)..sort(),
          'insertion sort': (list) => insertionSort(List.of(list)),
        },
      ),
    );
