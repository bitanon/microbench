// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// Benchmark classes: reusable, with setup and teardown, measured one at a
// time. `measure()` returns the raw `Measurement` with all its statistics.
//
//   dart run example/class_example.dart

import 'dart:convert';

import 'package:microbench/microbench.dart';

const options = MeasureOptions.quick;

class JsonDecode extends SyncBenchmark {
  JsonDecode(this.count) : super('jsonDecode');

  final int count;
  late String text;

  // Untimed: builds the input once.
  @override
  void setup() {
    text = jsonEncode([
      for (var i = 0; i < count; i++) {'id': i, 'name': 'item $i'},
    ]);
  }

  @override
  int get size => text.length; // bytes per run, for throughput

  @override
  Object? run() => jsonDecode(text);
}

/// The same work through a stream, to show [AsyncBenchmark].
class JsonDecodeStream extends AsyncBenchmark {
  JsonDecodeStream(this.text) : super('stream decoder', text.length);

  final String text;

  @override
  Future<Object?> run() => Stream.value(text).transform(json.decoder).first;
}

Future<void> main() async {
  // 1. One benchmark, every statistic.
  final m = await JsonDecode(100).measure(options);
  print('${formatDuration(m.runtimeMicros)} per run');
  print('fastest ${formatDuration(m.bestMicros)}, '
      'slowest ${formatDuration(m.worstMicros)}');
  print('${formatCount(m.runsPerSecond)} runs/s, '
      '${formatByteRate(m.throughput)}, '
      '${formatByteRate(m.throughput, ByteUnits.bits)}');
  print('cv ${formatDecimal(m.cv * 100)}% over ${m.samples} samples, '
      '${m.runs} runs\n');

  // 2. One line per benchmark.
  await JsonDecode(1000).report(options: options);

  // 3. Several against the first, in the terminal.
  final input = JsonDecode(100)..setup();
  await JsonDecode(100).compareWith(
    [JsonDecodeStream(input.text)],
    options: options,
    verify: true, // both must decode to the same value
  );
}
