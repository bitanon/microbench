# Regressions and CI

A baseline row answers "which implementation is faster?". A saved baseline
answers "did my change make this slower?". This guide is about the second.

## Save, change, compare

On the revision you trust, save every result:

```sh
dart run microbench --save=before.jsonl
```

`--save` writes one JSON line per table, with every sample. Then make your
change, and measure again on the **same machine, SDK and target**:

```sh
dart run microbench --baseline=before.jsonl
```

After the tables, a summary compares each cell with the saved one:

```text
Compared with before.jsonl:

Benchmark                              Before     After      Change  Verdict
Join 1000 words / StringBuffer / Rate  20.27 µs   20.38 µs   +0.5%   unchanged
Join 1000 words / join / Rate          9.14 µs    10.13 µs   +10.8%  regression

1 regression, 1 unchanged; geomean +5.6% over 2 cells
```

The summary ends with the geometric mean change of time over the cells
measured in both runs. The program exits with code 1 when any cell
regressed, whatever the geomean.

The summary follows the report in its format: after a Markdown report
(`--format=md`, or a first `--out` file ending in `.md`), it is a Markdown
table. After a report that other tools read, such as `--format=json` or
`csv`, it goes to standard error as text, so the report still parses.

## What counts as a regression

The diff compares time per run, whatever the table shows. A cell is a
**regression** when both hold:

1. it got slower by more than the threshold (`--threshold=PCT`, 5% by
   default), and
2. its samples differ significantly from the saved ones (a Mann-Whitney U
   test at the 5% level), so the change is not just noise.

**Improvements** are the same, the other way. Everything else is
**unchanged**. With fewer than three samples on either side, the threshold
alone decides. Cells found in only one run show as **added** or
**removed**, and never fail the check.

Pick a threshold above the run-to-run noise of your machine: run the same
revision twice with `--save`, `diff` the two, and look at the biggest
change. On a quiet desktop that is usually well under 1%; shared CI runners
are noisier, often a few percent.

## Compare two saved runs

To compare without measuring again, save both runs and diff them:

```sh
dart run microbench --save=after.jsonl
dart run microbench diff before.jsonl after.jsonl
dart run microbench diff --threshold=10 before.jsonl after.jsonl
dart run microbench diff --format=md before.jsonl after.jsonl    # a table for a pull request comment
dart run microbench diff -o diff.json before.jsonl after.jsonl   # also a file; its extension picks the format
```

`--format` is `text` (the default), `md` or `json`. The JSON holds the
threshold, the geomean, the notes, the warnings, and each change with its
label, verdict, times in microseconds, ratio, p-value and whether it was
kept.
The exit code is 1 on a regression whatever the format.

If the runs used a different runtime, Dart version or operating system, the
diff says so in a `Warning:` line: such times are not comparable. `Note:`
lines name the commits the runs measured, when the runner recorded them,
and a change of microbench version (major.minor), which may measure
differently. Neither changes the exit code.

Cells that the new run kept from the old one, as
[`--update`](running-benchmarks.md#updating-part-of-a-report) keeps the
suites it does not measure again, are left out of the table and counted
as "not measured again".

## Keep names stable

Cells are matched by table title, suite, row and column. Renaming any of
them shows as one removal and one addition. When the meaning of a benchmark
changes, rename it on purpose and save a fresh baseline.

One file holds every program of a run. When `dart run microbench` runs
several programs, it saves the tables of each in the `--save` file, and
records with every table the program that measured it, by its path in the
project. With `--baseline`, each program then compares only with its own
tables, so another program's rows never show as removed, and a single
program checked against a file of all of them works too. A file saved by an
older microbench, or a program started without the runner, has no program
names: the program then compares with the tables of the titles it measures.

`microbench diff` matches the same way when either file holds the tables
of several programs, all named: each cell within its program, labeled with
its path, such as `benchmark/aes.dart / CTR / encode / Rate`. Two files of
one program each match by title alone, so you can compare two programs on
purpose.

The program's path is part of its name: moving or renaming a program file
renames all its cells, which then show as added. Save a fresh baseline
after you move one.

A file holds the tables of one target. The runner refuses `--save`,
`--update` and `--out` with several targets: save each target in a run of
its own. On `js` and `wasm`, where a program cannot read files, the runner
compares the run with `--baseline` itself, the same way, so the check
works on every target.

## In GitHub Actions

Measure the base branch and the pull request in the same job, so both run on
the same machine:

```yaml
name: Benchmarks
on: pull_request

jobs:
  benchmark:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - uses: dart-lang/setup-dart@v1

      - name: Measure the base branch
        run: |
          git checkout ${{ github.event.pull_request.base.sha }}
          dart pub get
          dart run microbench --save=/tmp/base.jsonl

      - name: Measure this pull request
        run: |
          git checkout ${{ github.event.pull_request.head.sha }}
          dart pub get
          dart run microbench --baseline=/tmp/base.jsonl --threshold=10
```

CI machines are shared and noisy: use a higher threshold than you would
locally, and treat a failure as a reason to look, not as proof. Add
`--fail-on-warning` to fail the job when a table has a
[warning](reading-results.md#warnings), such as a cell that varied by more
than 10% because the runner was busy. For numbers
you publish, use a quiet machine of your own and `--full`.

## In code

`BenchmarkDiff` does the same from Dart, for example in a script that
posts a comment:

```dart
final diff = BenchmarkDiff(
  Comparison.parseAll(File('before.jsonl').readAsStringSync()),
  Comparison.parseAll(File('after.jsonl').readAsStringSync()),
  threshold: 0.05,
);
print(diff.render());
for (final c in diff.regressions) {
  print('${c.label}: ${c.ratio}x the time (p = ${c.pValue})');
}
```

The [regression example](../example/regression_example.dart) runs as is.

[All guides](README.md) · Next: [Custom tables and reports](custom-reports.md)
