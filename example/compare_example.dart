// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// `compare`: a table from a map of closures, sync or async, measured right
// away. The result is data you can use in code.
//
//   dart run example/compare_example.dart --thorough

import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => runMain(
      args.isEmpty ? ['--quick'] : args,
      () async {
        final numbers = List.generate(10000, (i) => i);

        // `verify: true` checks that every closure returns the same sum
        // before anything is timed.
        final table = await compare(
          'Sum 10000 ints',
          {
            'for loop': () {
              var sum = 0;
              for (var i = 0; i < numbers.length; i++) {
                sum += numbers[i];
              }
              return sum;
            },
            'for-in': () {
              var sum = 0;
              for (final n in numbers) {
                sum += n;
              }
              return sum;
            },
            'fold': () => numbers.fold<int>(0, (a, b) => a + b),
            'reduce': () => numbers.reduce((a, b) => a + b),
          },
          verify: true,
        );

        // Find the winner in code: every cell knows whether it is best.
        final group = table.groups.single;
        for (var row = 0; row < group.rows.length; row++) {
          if (table.cell(group, row, 0).isBest) {
            print('Fastest: ${group.rows[row].name}\n');
          }
        }

        // Closures that return a Future are awaited on every run.
        await compare('Complete a Future', {
          'Future.value': () => Future.value(1),
          'Future.microtask': () => Future.microtask(() => 1),
          'Future.delayed(zero)': () => Future.delayed(Duration.zero, () => 1),
        });
      },
    );
