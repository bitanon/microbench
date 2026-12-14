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
/// [Metric.perSecond] or [Metric.timePer] for a unit of your own, or
/// construct your own. [inUnits] writes a built-in metric in other units.
///
/// {@category Measuring}
final class Metric {
  /// Creates a metric.
  const Metric({
    required this.name,
    required this.score,
    required this.format,
  })  : _bytes = null,
        _time = null,
        _per = null;

  const Metric._({
    required this.name,
    required this.score,
    required this.format,
    ByteUnits? bytes,
    TimeUnit? time,
    String? per,
  })  : _bytes = bytes,
        _time = time,
        _per = per;

  /// Units per second, for a benchmark whose `size` counts [unit]s:
  /// `Metric.perSecond('chars')` prints `1.2 Mchars/s`.
  factory Metric.perSecond(String unit) {
    return Metric(
      name: '$unit/s',
      score: _speed,
      format: (m) => formatCount(m.throughput, '$unit/s'),
    );
  }

  /// The time of one [unit], for a benchmark whose `size` counts them, with
  /// 3 significant digits: `Metric.timePer('B')` prints `1.17 ns/B`. A
  /// shorter time scores higher. Named `Time per <unit>`.
  factory Metric.timePer(String unit) => Metric._timePer(unit, TimeUnit.auto);

  Metric._timePer(String unit, TimeUnit time)
      : this._(
          name: 'Time per $unit',
          score: _speed,
          format: (m) => formatTimePer(m.runtimeMicros, m.size, unit, time),
          time: time,
          per: unit,
        );

  Metric._runtimeIn(TimeUnit time)
      : this._(
          name: 'Runtime',
          score: _rate,
          format: (m) => formatDuration(m.runtimeMicros, time),
          time: time,
        );

  /// The built-in metric called [name], or a [Metric.perSecond] metric for a
  /// name ending in `/s`, or a [Metric.timePer] metric for a name starting
  /// with `Time per `; `null` for any other name. Restores metrics saved by
  /// name in JSON.
  static Metric? byName(String name) => switch (name) {
        'Throughput' => throughput,
        'Rate' => rate,
        'Runtime' => runtime,
        _ when name.endsWith('/s') =>
          Metric.perSecond(name.substring(0, name.length - 2)),
        _ when name.startsWith('Time per ') =>
          Metric.timePer(name.substring('Time per '.length)),
        _ => null,
      };

  /// Bytes per second, for a benchmark whose `size` counts bytes per run,
  /// in powers of 1000: `852 MB/s`. See [inUnits] for others.
  static const throughput = Metric._(
    name: 'Throughput',
    score: _speed,
    format: _siRate,
    bytes: ByteUnits.si,
  );

  static const _iecThroughput = Metric._(
    name: 'Throughput',
    score: _speed,
    format: _iecRate,
    bytes: ByteUnits.iec,
  );

  static const _bitThroughput = Metric._(
    name: 'Throughput',
    score: _speed,
    format: _bitRate,
    bytes: ByteUnits.bits,
  );

  /// Runs per second, for a benchmark that does one operation per run:
  /// `8.57 kops/s`.
  static const rate = Metric(
    name: 'Rate',
    score: _rate,
    format: _opsRate,
  );

  /// Time of one run, `Measurement.runtimeMicros`; a shorter time scores
  /// higher.
  static const runtime = Metric._(
    name: 'Runtime',
    score: _rate,
    format: _runtime,
    time: TimeUnit.auto,
  );

  /// A short name, used in headings and JSON.
  final String name;

  /// The higher-is-better value of a measurement.
  final double Function(Measurement m) score;

  /// The text shown for a measurement.
  final String Function(Measurement m) format;

  /// The byte units of [throughput] and its variants.
  final ByteUnits? _bytes;

  /// The time unit of [runtime], [Metric.timePer] and their variants.
  final TimeUnit? _time;

  /// The unit of [Metric.timePer].
  final String? _per;

  /// This metric, written in [bytes] (for [throughput]) or [time] (for
  /// [runtime] and [Metric.timePer]): a metric of the same name and score
  /// that prints, say, `6.82 Gbit/s` instead of `852 MB/s`. An argument
  /// left `null` keeps this metric's units. Any other metric is returned
  /// unchanged.
  Metric inUnits({ByteUnits? bytes, TimeUnit? time}) {
    final own = _bytes;
    if (own != null) {
      return switch (bytes ?? own) {
        ByteUnits.si => throughput,
        ByteUnits.iec => _iecThroughput,
        ByteUnits.bits => _bitThroughput,
      };
    }
    final from = _time;
    if (from == null || time == null || time == from) return this;
    return switch (_per) {
      final per? => Metric._timePer(per, time),
      _ => time == TimeUnit.auto ? runtime : Metric._runtimeIn(time),
    };
  }

  static double _speed(Measurement m) => m.throughput;
  static double _rate(Measurement m) => m.runsPerSecond;
  static String _siRate(Measurement m) => formatByteRate(m.throughput);
  static String _iecRate(Measurement m) =>
      formatByteRate(m.throughput, ByteUnits.iec);
  static String _bitRate(Measurement m) =>
      formatByteRate(m.throughput, ByteUnits.bits);
  static String _opsRate(Measurement m) =>
      formatCount(m.runsPerSecond, 'ops/s');
  static String _runtime(Measurement m) => formatDuration(m.runtimeMicros);
}
