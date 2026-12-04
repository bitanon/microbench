# Getting trustworthy numbers

A microbenchmark measures a few microseconds of work on a machine doing a
thousand other things. These habits keep that noise out of your
conclusions.

## Measure the right code

- **Return the result of the work** from `run()` or from your closure. If
  nothing uses a result, the compiler may skip the work, and you measure an
  empty loop. A run under 1 ns gets a warning below the table.
- **Keep setup out of the timed part.** Build inputs in the constructor, in
  `setup()`, or before `compare`, never inside `run()`.
- **Check that variants agree.** `--verify` runs each row once and compares
  its result with the baseline's before timing anything. A fast wrong answer
  is not a win.
- **Check that the work scales.** If 1 MB takes as long as 1 KB, `run()`
  probably does not process its input. Tables warn about this as well.

## Measure on the runtime you ship

- **Publish numbers from AOT-compiled code.** `dart run` uses the JIT,
  which keeps optimizing while you measure. `dart run microbench run`
  compiles to native code by default.
- **Measure the web on the web.** dart2js and dart2wasm have different
  costs from the VM: integers are doubles on JavaScript, for one.
  `--target=js,wasm` runs the same programs there.
- Every saved result records its runtime, Dart version and time. Do not
  mix results from different runtimes or machines in one comparison.

## Control the machine

- Run on an idle machine, plugged in, with one benchmark process at a time.
  Two benchmarks running at once slow each other down unevenly.
- Close browsers, IDE indexers and builds.
- For published numbers, run the same machine every time and name it in the
  report.

microbench helps here: the rows of a column are measured in alternating
rounds (A B B A), so a slowdown halfway through hits every row about
equally instead of whichever row was running. Raise
`BenchmarkOptions.rounds`, or use `--thorough`, when results jump around.

## Read the result with its noise

- **`≈` means probably noise.** A cell whose samples do not differ
  significantly from the baseline's (Mann-Whitney U test, p ≥ 0.05) is
  marked `≈`. Its ratio is not evidence of anything.
- **Look at the spread.** `Measurement.cv` (standard deviation over mean)
  and `relativeDeviation` show how much samples vary. A 3% difference means
  little when samples spread by 5%.
- **Small differences need long runs.** `--thorough` measures 5 s per
  benchmark in 8 rounds. If a difference only shows up with `--quick`,
  it is not there.
- **Regressions need a threshold.** `--baseline` reports a regression only
  when a benchmark is slower by more than `--threshold` percent (default 5)
  *and* the difference is significant.

## Report honestly

- Say which machine, runtime and Dart version produced the numbers
  (`environmentSummary()` from `package:microbench/io.dart`).
- Keep the code that produced them next to them, so others can rerun it.
- Show the inputs: a speedup on 32 bytes often vanishes at 1 MB, and the
  other way round. `matrix` makes the input sizes columns.
