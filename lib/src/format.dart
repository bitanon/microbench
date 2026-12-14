// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

const _prefixes = ['', 'k', 'M', 'G', 'T', 'P', 'E', 'Z', 'Y'];
const _binaryPrefixes = ['', 'Ki', 'Mi', 'Gi', 'Ti', 'Pi', 'Ei', 'Zi', 'Yi'];

/// The units a byte rate is written in.
///
/// {@category Reporting}
enum ByteUnits {
  /// Bytes, in powers of 1000: `852 MB/s`. The default, as in Go's
  /// `testing` package.
  si,

  /// Bytes, in powers of 1024: `813 MiB/s`.
  iec,

  /// Bits, in powers of 1000: `6.82 Gbit/s`, as microbench wrote rates
  /// before 0.10.0.
  bits,
}

/// The unit a duration is written in.
///
/// {@category Reporting}
enum TimeUnit {
  /// The largest unit in which the value is at least 1.
  auto,

  /// Nanoseconds.
  ns,

  /// Microseconds, written `µs`.
  us,

  /// Milliseconds.
  ms,

  /// Seconds.
  s,
}

/// [value] with at most [precision] decimals and no trailing zeros:
/// `formatDecimal(1.50)` is `1.5`, `formatDecimal(2.0)` is `2`.
///
/// {@category Reporting}
String formatDecimal(num value, [int precision = 2]) {
  final res = value.toStringAsFixed(precision);
  if (!res.contains('.')) return res;
  var end = res.length;
  while (res.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  if (res.codeUnitAt(end - 1) == 0x2E) end--;
  return res.substring(0, end);
}

/// [value] with [digits] significant digits, at most 20 decimals and no
/// trailing zeros: `_significant(0.012345, 3)` is `0.0123`.
String _significant(double value, int digits) {
  var decimals = digits - 1;
  var v = value.abs();
  while (v >= 10 && decimals > 0) {
    v /= 10;
    decimals--;
  }
  while (v > 0 && v < 1 && decimals < 20) {
    v *= 10;
    decimals++;
  }
  return formatDecimal(value, decimals);
}

/// [value] divided by [base] until below it, with the prefix of that
/// power: `(1.5, 'k')` for 1500 and base 1000.
(double, String) _scale(double value, double base, List<String> prefixes) {
  var i = 0;
  while (value >= base && value.isFinite && i < prefixes.length - 1) {
    value /= base;
    i++;
  }
  return (value, prefixes[i]);
}

/// A byte count in binary units, with 3 significant digits:
/// `formatSize(1536)` is `1.5 KiB`, `formatSize(133575803)` is `127 MiB`.
///
/// {@category Reporting}
String formatSize(num bytes) {
  final (value, prefix) = _scale(bytes.toDouble(), 1024, _binaryPrefixes);
  return '${_significant(value, 3)} ${prefix}B';
}

/// A rate of bytes per second in [units], with 3 significant digits:
/// `formatByteRate(125000)` is `125 kB/s`, `122 KiB/s` with
/// [ByteUnits.iec], and `1 Mbit/s` with [ByteUnits.bits];
/// `formatByteRate(22470000)` is `22.5 MB/s`.
///
/// {@category Reporting}
String formatByteRate(num bytesPerSecond, [ByteUnits units = ByteUnits.si]) {
  final bytes = bytesPerSecond.toDouble();
  final (value, prefix) = switch (units) {
    ByteUnits.si => _scale(bytes, 1000, _prefixes),
    ByteUnits.iec => _scale(bytes, 1024, _binaryPrefixes),
    ByteUnits.bits => _scale(bytes * 8, 1000, _prefixes),
  };
  final unit = units == ByteUnits.bits ? 'bit' : 'B';
  return '${_significant(value, 3)} $prefix$unit/s';
}

/// A count with a decimal prefix and 3 significant digits:
/// `formatCount(1234567)` is `1.23M`, `formatCount(22470)` is `22.5k`.
/// With a [unit], the prefix joins it after a space:
/// `formatCount(8570, 'ops/s')` is `8.57 kops/s`.
///
/// {@category Reporting}
String formatCount(num value, [String unit = '']) {
  final (v, prefix) = _scale(value.toDouble(), 1000, _prefixes);
  final text = _significant(v, 3);
  return unit.isEmpty ? '$text$prefix' : '$text $prefix$unit';
}

/// A duration given in microseconds, in [unit]: by default the largest of
/// `ns`, `µs`, `ms` and `s` in which it is at least 1, so
/// `formatDuration(1500)` is `1.5 ms` and
/// `formatDuration(1500, TimeUnit.us)` is `1500 µs`. A value below 1 in its
/// unit keeps 3 significant digits.
///
/// {@category Reporting}
String formatDuration(num micros, [TimeUnit unit = TimeUnit.auto]) =>
    _duration(micros.toDouble(), unit, null);

/// [micros] in [unit], with [digits] significant digits, or else 2
/// decimals (3 significant digits below 1).
String _duration(double micros, TimeUnit unit, int? digits) {
  final u = unit != TimeUnit.auto
      ? unit
      : micros < 1
          ? TimeUnit.ns
          : micros < 1000
              ? TimeUnit.us
              : micros < 1e6
                  ? TimeUnit.ms
                  : TimeUnit.s;
  final (value, symbol) = switch (u) {
    TimeUnit.ns => (micros * 1000, 'ns'),
    TimeUnit.ms => (micros / 1000, 'ms'),
    TimeUnit.s => (micros / 1e6, 's'),
    _ => (micros, '\u00b5s'),
  };
  final text = digits != null
      ? _significant(value, digits)
      : value != 0 && value.abs() < 1
          ? _significant(value, 3)
          : formatDecimal(value);
  return '$text $symbol';
}

/// The time of one [per], given the [micros] of a run over [size] of them,
/// in [unit], with 3 significant digits: `1.17 ns/B`.
String formatTimePer(double micros, int size, String per, TimeUnit unit) =>
    '${_duration(micros / size, unit, 3)}/$per';

/// `2.5x faster` or `2.5x slower` for [score] against [baseline], wrapped in
/// [prefix] and [suffix], even `1x` when they are equal to two decimals;
/// empty only when either is not positive.
///
/// {@category Reporting}
String formatRatio(
  double score,
  double baseline, [
  String prefix = '',
  String suffix = '',
]) {
  if (score <= 0 || baseline <= 0) return '';
  final faster = score >= baseline;
  final ratio = faster ? score / baseline : baseline / score;
  final text = formatDecimal(ratio);
  return '$prefix${text}x ${faster ? 'faster' : 'slower'}$suffix';
}
