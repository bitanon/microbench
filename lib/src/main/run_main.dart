part of 'main.dart';

/// Runs a benchmark program's [body] with options from [args], the command
/// line given to `main`.
///
/// Every `compare`, `matrix`, `runComparison` and `benchmark` inside [body]
/// picks up the options (see [runMainUsage]) unless its own arguments say
/// otherwise. Settings not given by [args] come from any enclosing
/// [BenchmarkSettings.apply]. Benchmarks declared with `benchmark` run at the end.
///
/// ```dart
/// Future<void> main(List<String> args) => runMain(args, () async {
///   await compare('sum', {'loop': sumLoop, 'fold': sumFold});
/// });
/// ```
///
/// A `void main()` that calls `compare` or `runComparison` directly needs no
/// `runMain`: those read the `MICROBENCH_ARGS` environment variable through
/// [BenchmarkSettings.current] (see its documentation).
///
/// Writing files (`--out`, `--save`, `--baseline`) needs `dart:io`; on the
/// web, redirect the output instead. An invalid option prints the usage and
/// sets exit code 64; a regression against `--baseline` sets exit code 1.
Future<void> runMain(List<String> args, FutureOr<void> Function() body) async {
  final console = platform.standardOutput();
  final effective = effectiveArgs(args);
  final values = programOptionValues(effective);
  if (values == null || values.containsKey('-h')) {
    console.write(values == null
        ? 'Invalid argument: ${_badArgument(effective)}\n\n$runMainUsage'
        : runMainUsage);
    if (values == null) platform.setExitCode(64);
    return;
  }

  final outer = BenchmarkSettings.current;
  final outPath = values['--out'];
  final format = values['--format'] ?? _formatOfPath(outPath, outer.formats);
  final fileRenderer = _rendererNamed(format, outer.formats);
  final threshold = double.tryParse(values['--threshold'] ?? '5');
  if (fileRenderer == null || threshold == null) {
    console.write('Invalid --format or --threshold\n\n$runMainUsage');
    platform.setExitCode(64);
    return;
  }
  final parsed = parseSettings(effectiveArgs(args), formats: outer.formats);

  final filter = values['--filter'];
  final sink = outPath == null
      ? outer.out ?? console
      : platform.openOutput(outPath, echo: true);
  final tables = <Comparison>[];
  final settings = BenchmarkSettings(
    options: parsed.options ?? outer.options,
    filter: filter == null ? outer.filter : parsed.filter,
    renderer: values.containsKey('--format') || outPath != null
        ? fileRenderer
        : parsed.renderer ?? outer.renderer ?? fileRenderer,
    formats: outer.formats,
    out: sink,
    verify: parsed.verify || outer.verify,
    onComparison: (table) {
      tables.add(table);
      outer.onComparison?.call(table);
    },
  );
  try {
    await settings.apply(() async {
      await body();
      await runRegistered();
    });
    final save = values['--save'];
    if (save != null) {
      platform.writeText(
          save, [for (final t in tables) '${jsonEncode(t.toJson())}\n'].join());
    }
    final baseline = values['--baseline'];
    if (baseline != null) {
      final diff = BenchmarkDiff(
        parseComparisons(platform.readText(baseline)),
        tables,
        threshold: threshold / 100,
      );
      sink.write('\nCompared with $baseline:\n\n${diff.render()}');
      if (diff.regressions.isNotEmpty) platform.setExitCode(1);
    }
  } finally {
    if (outPath != null) platform.closeOutput(sink);
  }
}
