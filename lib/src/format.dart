// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

const _sizeUnits = ['B', 'KB', 'MB', 'GB', 'TB', 'PB', 'EB', 'ZB', 'YB'];
const _bitUnits = [
  'bps',
  'Kbps',
  'Mbps',
  'Gbps',
  'Tbps',
  'Pbps',
  'Ebps',
  'Zbps',
  'Ybps',
];
const _countUnits = ['', 'K', 'M', 'G', 'T', 'P', 'E'];

/// [value] with at most [precision] decimals and no trailing zeros:
/// `formatDecimal(1.50)` is `1.5`, `formatDecimal(2.0)` is `2`.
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

/// A byte count in binary units: `formatSize(1536)` is `1.5KB`.
String formatSize(num bytes) {
  var value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && value.isFinite && i < _sizeUnits.length - 1) {
    value /= 1024;
    i++;
  }
  return '${formatDecimal(value)}${_sizeUnits[i]}';
}

/// A byte rate as bits per second in decimal units:
/// `formatBitRate(125000)` is `1 Mbps`. Values of 100 or more in their unit
/// are rounded to whole numbers.
String formatBitRate(num bytesPerSecond) {
  var value = bytesPerSecond * 8.0;
  var i = 0;
  while (value >= 1000 && value.isFinite && i < _bitUnits.length - 1) {
    value /= 1000;
    i++;
  }
  if (value >= 100) value = value.roundToDouble();
  return '${formatDecimal(value)} ${_bitUnits[i]}';
}

/// A count with a decimal suffix: `formatCount(1234567)` is `1.23M`.
String formatCount(num value) {
  var v = value.toDouble();
  var i = 0;
  while (v >= 1000 && v.isFinite && i < _countUnits.length - 1) {
    v /= 1000;
    i++;
  }
  return '${formatDecimal(v)}${_countUnits[i]}';
}

/// A duration given in microseconds, in the largest fitting unit among
/// `ns`, `us`, `ms` and `s`: `formatDuration(1500)` is `1.5 ms`.
String formatDuration(num micros) {
  if (micros < 1) return '${formatDecimal(micros * 1000)} ns';
  if (micros < 1000) return '${formatDecimal(micros)} us';
  if (micros < 1e6) return '${formatDecimal(micros / 1000)} ms';
  return '${formatDecimal(micros / 1e6)} s';
}

/// `2.5x faster` or `2.5x slower` for [score] against [baseline], wrapped in
/// [prefix] and [suffix]; empty when either is not positive or they are
/// equal to two decimals.
String ratioText(
  double score,
  double baseline, [
  String prefix = '',
  String suffix = '',
]) {
  if (score <= 0 || baseline <= 0) return '';
  final faster = score >= baseline;
  final ratio = faster ? score / baseline : baseline / score;
  final text = formatDecimal(ratio);
  if (text == '1') return '';
  return '$prefix${text}x ${faster ? 'faster' : 'slower'}$suffix';
}
