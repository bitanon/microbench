// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

// microbench's own benchmark: does a change to the harness slow the code it
// measures? Any code a benchmark program can reach is compiled into it, so a
// change can slow measured code even when it runs outside the timed batches.
// Run it on an idle machine, before and after a change, and compare:
//
//   dart run microbench --full --save=build/harness.jsonl benchmark/harness_benchmark.dart
//   dart run microbench diff build/harness-0.9.2.jsonl build/harness.jsonl
//
// Saved cells are matched by title, suite and row name: add rows, but never
// rename or remove one.

import 'dart:typed_data';

import 'package:microbench/microbench.dart';

Future<void> main(List<String> args) => microbench(args, () async {
      final bytes64 = _bytes(64);
      final bytes1k = _bytes(1024);
      final hex1k = _encodeHex(bytes1k);

      // The time the harness adds around a run.
      await compareTable(
        title: 'Harness overhead',
        metric: Metric.rate,
        columns: ['Rate'],
        suites: {
          'empty run': (_) => [_EmptySync(), _EmptyAsync()],
          'allocate 64 items': (_) => [_NewBytes(), _NewList()],
        },
      );

      // Canaries: each loop as a top-level function and as a method whose
      // name the SDK's codecs and sinks also use. A dynamic call to one of
      // those names anywhere in the program makes AOT assume any argument
      // reaches every method of that name, and the method's loop loses its
      // typed element access (0.9.0 slowed decoders 2-3x this way). Equal
      // rows here mean the harness made no such call.
      await compareTable(
        title: 'Typed calls',
        rowHeader: 'Called as',
        columns: ['Throughput'],
        suites: {
          'xor 64 bytes': (_) => [_XorFunction(bytes64), _XorMethod(bytes64)],
          'Base-16 decode 1 KiB': (_) =>
              [_DecodeFunction(hex1k), _DecodeMethod(hex1k)],
          'Base-16 encode 1 KiB': (_) =>
              [_EncodeFunction(bytes1k), _EncodeMethod(bytes1k)],
          'sum 1 KiB': (_) => [_SumFunction(bytes1k), _SumMethod(bytes1k)],
        },
      );

      // Declared benchmarks: closures, measured when the body ends. A suite
      // each, since --verify wants every row of a suite to agree; rows added
      // after 0.9.2 have no baseline cell.
      suite('Closures', () {
        suite('empty run', () => benchmark('closure', () => null));
        suite('xor 64 bytes', () => benchmark('closure', () => _xor(bytes64)));
        // The result passed to consume() instead of returned: one store more.
        suite('xor 64 bytes, consumed', () {
          benchmark('closure', () {
            consume(_xor(bytes64));
            return null;
          });
        });
        // consume() on every item, in a loop and as a tear-off.
        suite('consume 64 bytes', () {
          benchmark('for loop', () {
            for (var i = 0; i < bytes64.length; i++) {
              consume(bytes64[i]);
            }
            return null;
          });
          benchmark('forEach', () => bytes64.forEach(consume));
        });
        // Suite hooks run outside the timed batches: this row should equal
        // 'xor 64 bytes'.
        suite('xor 64 bytes, hooked', () {
          var input = Uint8List(0);
          setupAll(() => input = _bytes(64));
          setup(() {});
          teardown(() {});
          benchmark('closure', () => _xor(input));
        });
      });
    });

/// [length] bytes of a fixed pattern.
Uint8List _bytes(int length) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 7 + 3) & 0xff]);

class _EmptySync extends SyncBenchmark {
  _EmptySync() : super('sync');

  @override
  Object? run() => null;
}

class _EmptyAsync extends AsyncBenchmark {
  _EmptyAsync() : super('async');

  @override
  Future<Object?> run() async => null;
}

class _NewBytes extends SyncBenchmark {
  _NewBytes() : super('Uint8List');

  @override
  Object? run() => Uint8List(64);
}

class _NewList extends SyncBenchmark {
  _NewList() : super('List.filled');

  @override
  Object? run() => List<int>.filled(64, 0);
}

// The functions and methods below have the same bodies on purpose: a method
// that called its function would pass its own argument type on to it.

int _xor(List<int> input) {
  var x = 0;
  for (var i = 0; i < input.length; i++) {
    x ^= input[i];
  }
  return x;
}

class _Xor {
  const _Xor();

  int convert(List<int> input) {
    var x = 0;
    for (var i = 0; i < input.length; i++) {
      x ^= input[i];
    }
    return x;
  }
}

/// The value of each hex digit's code unit, or -1.
final Int8List _hexValues = () {
  final table = Int8List(256)..fillRange(0, 256, -1);
  for (var i = 0; i < 10; i++) {
    table[0x30 + i] = i;
  }
  for (var i = 0; i < 6; i++) {
    table[0x41 + i] = 10 + i;
    table[0x61 + i] = 10 + i;
  }
  return table;
}();

/// The code units of the hex digits.
final Uint8List _hexDigits = Uint8List.fromList('0123456789abcdef'.codeUnits);

Uint8List _decodeHex(List<int> input) {
  final table = _hexValues;
  final out = Uint8List(input.length >> 1);
  for (var i = 0, j = 0; j < out.length; i += 2, j++) {
    final high = table[input[i]];
    final low = table[input[i + 1]];
    if ((high | low) < 0) throw FormatException('Not hex', input, i);
    out[j] = (high << 4) | low;
  }
  return out;
}

class _Base16Decoder {
  const _Base16Decoder();

  Uint8List decode(List<int> input) {
    final table = _hexValues;
    final out = Uint8List(input.length >> 1);
    for (var i = 0, j = 0; j < out.length; i += 2, j++) {
      final high = table[input[i]];
      final low = table[input[i + 1]];
      if ((high | low) < 0) throw FormatException('Not hex', input, i);
      out[j] = (high << 4) | low;
    }
    return out;
  }
}

Uint8List _encodeHex(List<int> input) {
  final digits = _hexDigits;
  final out = Uint8List(input.length << 1);
  for (var i = 0, j = 0; i < input.length; i++, j += 2) {
    final byte = input[i];
    out[j] = digits[byte >> 4];
    out[j + 1] = digits[byte & 0xf];
  }
  return out;
}

class _Base16Encoder {
  const _Base16Encoder();

  Uint8List encode(List<int> input) {
    final digits = _hexDigits;
    final out = Uint8List(input.length << 1);
    for (var i = 0, j = 0; i < input.length; i++, j += 2) {
      final byte = input[i];
      out[j] = digits[byte >> 4];
      out[j + 1] = digits[byte & 0xf];
    }
    return out;
  }
}

/// A Fletcher-style sum: both halves stay below 2^53 for 1 KiB.
int _sum(List<int> input) {
  var a = 0;
  var b = 0;
  for (var i = 0; i < input.length; i++) {
    a += input[i];
    b += a;
  }
  return a ^ b;
}

class _Sum {
  const _Sum();

  int add(List<int> input) {
    var a = 0;
    var b = 0;
    for (var i = 0; i < input.length; i++) {
      a += input[i];
      b += a;
    }
    return a ^ b;
  }
}

class _XorFunction extends SyncBenchmark {
  _XorFunction(this.input) : super('function', 64);

  final Uint8List input;

  @override
  Object? run() => _xor(input);
}

class _XorMethod extends SyncBenchmark {
  _XorMethod(this.input) : super('convert', 64);

  final Uint8List input;
  final _Xor xor = const _Xor();

  @override
  Object? run() => xor.convert(input);
}

class _DecodeFunction extends SyncBenchmark {
  _DecodeFunction(this.input) : super('function', 1024);

  final Uint8List input;

  @override
  Object? run() => _decodeHex(input);
}

class _DecodeMethod extends SyncBenchmark {
  _DecodeMethod(this.input) : super('decode', 1024);

  final Uint8List input;
  final _Base16Decoder decoder = const _Base16Decoder();

  @override
  Object? run() => decoder.decode(input);
}

class _EncodeFunction extends SyncBenchmark {
  _EncodeFunction(this.input) : super('function', 1024);

  final Uint8List input;

  @override
  Object? run() => _encodeHex(input);
}

class _EncodeMethod extends SyncBenchmark {
  _EncodeMethod(this.input) : super('encode', 1024);

  final Uint8List input;
  final _Base16Encoder encoder = const _Base16Encoder();

  @override
  Object? run() => encoder.encode(input);
}

class _SumFunction extends SyncBenchmark {
  _SumFunction(this.input) : super('function', 1024);

  final Uint8List input;

  @override
  Object? run() => _sum(input);
}

class _SumMethod extends SyncBenchmark {
  _SumMethod(this.input) : super('add', 1024);

  final Uint8List input;
  final _Sum summer = const _Sum();

  @override
  Object? run() => summer.add(input);
}
