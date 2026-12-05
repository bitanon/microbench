part of '../command.dart';

/// The arguments of the `run` command, which is the default.
Future<int> _run(List<String> args, void Function(String line) log) async {
  var targets = ['aot'];
  var outDir = 'build/microbench';
  final paths = <String>[];
  final passed = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      passed.addAll(args.skip(i + 1));
      break;
    } else if (arg.startsWith('--target=')) {
      targets = arg.substring(9).split(',');
    } else if (arg.startsWith('--out-dir=')) {
      outDir = arg.substring(10);
    } else if (isProgramOption(arg)) {
      passed.add(arg);
    } else if (arg.startsWith('-')) {
      throw FormatException('unknown option $arg');
    } else {
      paths.add(arg);
    }
  }
  return runBenchmarks(
    paths.isEmpty ? ['benchmark'] : paths,
    targets: targets,
    arguments: passed,
    outputDir: outDir,
    log: log,
  );
}
