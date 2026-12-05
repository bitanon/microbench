part of '../command.dart';

/// The `diff` command: compares two saved reports.
int _diff(List<String> args, void Function(String line) log) {
  var threshold = 5.0;
  final files = <String>[];
  for (final arg in args) {
    if (arg.startsWith('--threshold=')) {
      threshold = double.parse(arg.substring(12));
    } else if (arg.startsWith('-')) {
      throw FormatException('unknown option $arg');
    } else {
      files.add(arg);
    }
  }
  if (files.length != 2) {
    throw const FormatException('diff needs two files');
  }
  final diff = BenchmarkDiff(
    parseComparisons(File(files[0]).readAsStringSync()),
    parseComparisons(File(files[1]).readAsStringSync()),
    threshold: threshold / 100,
  );
  log(diff.render());
  return diff.regressions.isEmpty ? 0 : 1;
}
