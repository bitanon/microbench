// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Benchmark options shared by program and runner help.
const programOptionsUsage = '''
  --quick             short runs (BenchmarkOptions.quick)
  --thorough          long runs (BenchmarkOptions.thorough)
  --filter=REGEX      only rows whose "title / group / row" matches
  --format=FORMAT     text, markdown, html, json, or a registered name
                      (default: from the --out extension, else text)
  --out=FILE          write the tables to FILE as well as to the console
  --save=FILE         save all results as JSON lines, for --baseline
  --baseline=FILE     compare with saved results; exit code 1 on regressions
  --threshold=PCT     smallest change --baseline reports (default: 5)
  --verify            check that the rows of a group return equal results''';

/// Whether [argument] is a benchmark setting in its accepted command-line form.
bool isProgramOption(String argument) {
  final eq = argument.indexOf('=');
  final key = eq < 0 ? argument : argument.substring(0, eq);
  return eq < 0
      ? const ['--quick', '--thorough', '--verify'].contains(key)
      : const [
          '--filter',
          '--format',
          '--out',
          '--save',
          '--baseline',
          '--threshold'
        ].contains(key);
}
