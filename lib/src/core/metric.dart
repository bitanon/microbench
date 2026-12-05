// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

import 'format.dart';
import 'measurement.dart';

/// What a comparison ranks benchmarks by, and how it prints them.
///
/// [score] is higher-is-better: it picks the best cell, sizes the bars and
/// gives the ratios. [format] is the text shown for a measurement.
///
/// Built-in metrics: [throughput], [rate] and [runtime]. Use
/// [Metric.perSecond] for a custom unit, or construct your own.
class Metric {
  /// Creates a metric.
  const Metric({
    required this.name,
    required this.score,
    required this.format,
  });

  /// Units per second, for a benchmark whose `size` counts [unit]s:
  /// `Metric.perSecond('chars')` prints `1.2M chars/s`.
  factory Metric.perSecond(String unit) {
    return Metric(
      name: '$unit/s',
      score: _speed,
      format: (m) => '${formatCount(m.speed)} $unit/s',
    );
  }

  /// The built-in metric called [name], or a [Metric.perSecond] metric for a
  /// name ending in `/s`; `null` for any other name. Restores metrics saved
  /// by name in JSON.
  static Metric? byName(String name) {
    switch (name) {
      case 'Throughput':
        return throughput;
      case 'Rate':
        return rate;
      case 'Runtime':
        return runtime;
    }
    if (name.endsWith('/s')) {
      return Metric.perSecond(name.substring(0, name.length - 2));
    }
    return null;
  }

  /// Bits per second, for a benchmark whose `size` counts bytes per run.
  static const throughput = Metric(
    name: 'Throughput',
    score: _speed,
    format: _bitRate,
  );

  /// Runs per second, for a benchmark that does one operation per run.
  static const rate = Metric(
    name: 'Rate',
    score: _rate,
    format: _opsRate,
  );

  /// Time of one run, the low end of the batch samples; a shorter time
  /// scores higher.
  static const runtime = Metric(
    name: 'Runtime',
    score: _rate,
    format: _runtime,
  );

  /// A short name, used in headings and JSON.
  final String name;

  /// The higher-is-better value of a measurement.
  final double Function(Measurement m) score;

  /// The text shown for a measurement.
  final String Function(Measurement m) format;

  static double _speed(Measurement m) => m.speed;
  static double _rate(Measurement m) => m.rate;
  static String _bitRate(Measurement m) => formatBitRate(m.speed);
  static String _opsRate(Measurement m) => '${formatCount(m.rate)} ops/s';
  static String _runtime(Measurement m) => formatDuration(m.runtimeMicros);
}
