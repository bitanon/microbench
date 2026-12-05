part of 'suite.dart';

/// Measures every benchmark declared with [benchmark] that has not run yet,
/// as one table with a group per [group], and returns it; `null` when there
/// are none. Declared benchmarks run on their own after `main` returns, so
/// call this only to run them earlier or to get the table.
///
/// Throws:
/// - [ArgumentError] if the rows mix columns with plain benchmarks, or give
///   different columns.
Future<Comparison?> runRegistered() async {
  if (_entries.isEmpty) return null;
  final entries = List.of(_entries);
  _entries.clear();
  final groups = <String, List<_Declared>>{};
  for (final e in entries) {
    groups
        .putIfAbsent(e.group.isEmpty ? 'Benchmarks' : e.group, () => [])
        .add(e);
  }
  final settings = BenchmarkSettings.current;
  final out = settings.out ?? platform.standardOutput();
  final renderer = settings.renderer ?? const TextTableRenderer();
  final columns = entries.first.columns;
  if (columns == null) {
    var sized = true;
    for (final e in entries) {
      if (e.benchmarks.single.size <= 0) sized = false;
    }
    final metric = sized ? Metric.throughput : Metric.rate;
    return runComparison(
      columns: [metric.name],
      groups: {
        for (final g in groups.entries)
          g.key: (c) => [for (final e in g.value) e.benchmarks.single],
      },
      metric: metric,
      out: out,
      renderer: renderer,
    );
  }
  final sized = [
    for (final e in entries)
      for (final b in e.benchmarks) b.size,
  ].every((size) => size > 0);
  return runComparison(
    columns: columns,
    groups: {
      for (final g in groups.entries)
        g.key: (c) => [for (final e in g.value) e.benchmarks[c]],
    },
    metric: sized ? Metric.throughput : Metric.rate,
    out: out,
    renderer: renderer,
  );
}
