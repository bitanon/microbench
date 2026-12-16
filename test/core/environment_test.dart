// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Where the benchmarks run (lib/src/environment.dart), on every platform.
// The native keys are checked in platform/platform_io_test.dart.

import 'dart:async';

import 'package:microbench/src/environment.dart';
import 'package:microbench/src/version.dart';
import 'package:test/test.dart';

/// A clock that reads [values] in turn, then stays at the last one.
int Function() readings(List<int> values) {
  var i = 0;
  return () => values[i < values.length - 1 ? i++ : i];
}

void main() {
  group('currentEnvironment', () {
    test('the runtime, microbench version, asserts and timer', () {
      final env = currentEnvironment();
      expect(env['runtime'], detectRuntime());
      expect(env['microbench'], packageVersion);
      // Tests run with asserts on.
      expect(env['asserts'], 'on');
      expect(env['timer'], matches(RegExp(r'^[1-9][0-9]* ns$')));
      expect(DateTime.parse(env['time']!).isUtc, isTrue);
    });

    test('no commit unless the runner passes one', () {
      expect(currentEnvironment().containsKey('commit'), isFalse);
    });

    test('the program the runner names', () {
      expect(currentEnvironment().containsKey('program'), isFalse);
      runZoned(
        () => expect(currentEnvironment()['program'], 'benchmark/a.dart'),
        zoneValues: {programZoneKey: 'benchmark/a.dart'},
      );
    });
  });

  group('runnerProgram', () {
    test('null unless the runner names one, or when it names none', () {
      expect(runnerProgram(), isNull);
      expect(runZoned(runnerProgram, zoneValues: {programZoneKey: 'x.dart'}),
          'x.dart');
      expect(runZoned(runnerProgram, zoneValues: {programZoneKey: ''}), isNull);
    });
  });

  group('measuredBy', () {
    test('the major and minor version, or 0.9 or older', () {
      expect(measuredBy({'microbench': '0.10.2'}), '0.10');
      expect(measuredBy({'microbench': '1.2.3-dev'}), '1.2');
      expect(measuredBy({}), '0.9 or older');
    });
  });

  group('assertsEnabled', () {
    test('on in tests', () => expect(assertsEnabled(), isTrue));
  });

  group('timerResolution', () {
    test('a whole number of nanoseconds', () {
      final ns = timerResolution();
      expect(ns, isNotNull);
      expect(ns, greaterThanOrEqualTo(1));
      // No platform times coarser than a millisecond: dart2js on Node
      // without a `window` falls back to Date.now(), in steps of 1 ms.
      expect(ns, lessThanOrEqualTo(1000000));
    });
  });

  group('smallestStep', () {
    test('the smallest change of several tries', () {
      // Try 1: 10 -> 13; try 2: 13 -> 15; try 3: 15 -> 15 -> 19.
      expect(smallestStep(readings([10, 10, 13, 13, 15, 15, 15, 19]), tries: 3),
          2);
    });

    test('null when the reading never changes', () {
      expect(smallestStep(readings([7]), limit: 100), isNull);
    });

    test('the tries so far when it stops changing', () {
      expect(smallestStep(readings([1, 4, 4]), tries: 3, limit: 100), 3);
    });
  });

  group('majorMinor', () {
    test('the first two parts', () {
      expect(majorMinor('0.10.2'), '0.10');
      expect(majorMinor('1.0.0-dev.1'), '1.0');
      expect(majorMinor('2'), '2');
    });
  });
}
