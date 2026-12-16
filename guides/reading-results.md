# Reading the results

Read down a column to compare implementations on the same input. Start with
the metric and the best cell, then check the spread before acting on a
small lead.

## The text table

```text
Join 1000 words  Rate
  StringBuffer   49.3 kops/s (2.22x slower)
  join           110 kops/s [best]
  + operator     3.62 kops/s (30.26x slower)
```

- **Top-left** is the suite name: the name you gave `suite`.
- **The column header** is the metric (here `Rate`), or the input of that
  column when you gave `benchmark` a `column`.
- **`[best]`** marks the best score in a column (lowest time for runtime).
- **Every other row** shows how many times slower it is than that one,
  _in the same column_.

On a terminal, the same table shows in a box (see
[Output](running-benchmarks.md#output)): a green ★ marks the best cell, and
the others show their ratio in red after a down arrow, such as `↓2.22×`.

## Metrics: what the numbers mean

| You see         | Metric                      | Meaning                                              | Better is |
| --------------- | --------------------------- | ---------------------------------------------------- | --------- |
| `110 kops/s`    | Rate                        | runs per second                                      | higher    |
| `525 MB/s`      | Throughput                  | bytes processed per second, from the `size` you give | higher    |
| `8.58 Mchars/s` | `Metric.perSecond('chars')` | your unit per second                                 | higher    |
| `1.9 ns/B`      | `Metric.timePer('B')`       | time of one unit of the `size`                       | lower     |
| `9.13 µs`       | Runtime                     | time of one run                                      | lower     |

Prefixes are decimal, as in SI: `k` is thousand, `M` million, `G` billion.
Times use `ns` (nanoseconds), `µs` (microseconds), `ms` (milliseconds)
and `s`; one microsecond is a millionth of a second.

`benchmark` shows Rate unless you give a `size`, which switches to
Throughput.

## Units

Throughput is in bytes per second with decimal prefixes, as Go's `testing`
package and OpenSSL print it: `1 MB/s` is 1,000,000 bytes per second. Two
options change how tables write it:

- `--units=iec` writes powers of 1024: `1 MiB/s` is 1,048,576 bytes per
  second, so `852 MB/s` reads `813 MiB/s`.
- `--units=bits` writes bits per second: `852 MB/s` reads `6.82 Gbit/s`.
  microbench wrote rates this way before 0.10.0, as `6.82 Gbps`.

`--time-unit=ns` (or `us`, `ms`, `s`) writes every time in one unit, which
makes a column easier to compare by eye. In code, set
`RunSettings(units: ByteUnits.iec, timeUnit: TimeUnit.ns)`, or pass a metric
in other units, such as `Metric.throughput.inUnits(bytes: ByteUnits.bits)`.

Units change only how tables are written: `--save` keeps bytes per second
and microseconds, so saved runs compare the same whatever units each run
printed.

## Close results

```text
Same work twice  Rate
  first          111 kops/s (1x slower)
  second         111 kops/s [best]
  third          110 kops/s (1.01x slower)
```

A row other than the best always shows its ratio, even `1x` when the two
are equal to two decimals, as for `first`. A small ratio such as `1.01x`
can be noise: with `--full`, compare it with the `±` margins, and if the
difference matters, repeat the run on representative inputs.

## The geomean line

When two or more rows appear in two or more suites, such as libraries
compared over several algorithms, the table ends with one line that ranks
them overall:

```text
Geomean: crypto 1.75x slower · pointycastle 3.2x slower · hashlib [best]
```

Each row first gets the geometric mean of how many times slower it is than
the best of each column, over every cell it has, a best cell counting as
1: a row best in one cell and 4x slower in another comes out at 2x. The
row with the lowest mean is the winner and shows `[best]` (★ on a
terminal), even if it is not the best of any one column. Every other row
shows how many times its mean is the winner's; over the same cells, that
is the geometric mean of how many times slower it is than the winner, cell
by cell. One number hides where a row wins and loses, so read the cells
before acting on it.

Markdown and HTML tables compare with the baseline row instead, and write
the geometric mean of each row's ratios to it as a quote:
`Geomean vs baseline: crypto 1.75x slower (14 cells)`. They leave it out
when `CellStyle(ratios: false)` hides the ratios. In code,
`Comparison.geomeans` gives each row's ratio to the baseline and cell
count.

## Markdown and HTML tables

With `--format=md` (or `html`), cells get a bar and marks:

```text
| Benchmark       | Variant      | Rate                                          |
| --------------- | ------------ | --------------------------------------------- |
| Join 1000 words | StringBuffer | `███████░░░░░░░░░` <br> 49.6 kops/s           |
|                 | join         | `████████████████` <br> **109 kops/s** 🔺2.21x |
|                 | + operator   | `█░░░░░░░░░░░░░░░` <br> 3.61 kops/s 🔻13.72x   |
```

- **The bar** shows each value next to the best one; a full bar is the
  best.
- **Bold** is the best value in the column.
- **🔺2.21x**: that many times faster than the baseline row, the first by
  default; **🔻**: slower.
- **🌟** marks the baseline row when it is the best. The other rows always
  show their ratio, so a row that wins shows 🔺, never 🌟.

All of these can be changed or turned off with `CellStyle`.

## Warnings

Sometimes a table ends with a warning:

```text
Warning: "g / fast" takes 0.5 ns per run in "x": its work may have been
optimized away. Return the result from run().
```

- **Under 1 ns per run.** Check that the function returns its result and
  that the compiler has work to do on each call.
- **Varied by more than 10% between batches.** Something else on the
  machine competed for the CPU while measuring: a build, a browser, a
  virus scan. Close it and run again; the numbers in that row are
  unreliable.
- **Timed in batches shorter than 100 steps of the timer.** The clock
  moves in steps (saved as `timer`), so a short batch can be off by more
  than 1%. Give `MeasureOptions.batchTarget` a longer time.
- **Time barely changes as input grows.** Check how much of each input the
  function should visit. Constant time can be expected for an indexed lookup.

A warning never stops the run. To fail a CI job on one, pass
`--fail-on-warning`: the program, or `microbench report`, then exits with
code 1 when a table has a warning.

## Notes

A note says how the run differs from a release build. It is printed once,
before the "Measured on" line, and never fails a run:

```text
Note: Ran on the JIT, as debug builds do. Release builds are compiled ahead
of time and can rank code differently: measure them with dart run
microbench --target=aot.
```

- **Ran on the JIT.** `dart run file.dart` and `--target=jit` compile as
  the program runs. Release builds, and the runner's default `aot` target,
  compile ahead of time.
- **Ran with asserts on.** `dart run --enable-asserts`, and `dart test`,
  run every `assert`, which release builds leave out.

The "Measured on" line at the end of Markdown and HTML output also names
the program's peak memory on the VM (the largest of all `--processes`),
such as `peak memory 41.2 MiB`. It covers the whole program, the benchmarks
and microbench together, and is never compared. A report of several
programs names the largest of them.

## The one-line summary

`report` on a benchmark class prints a single line:

```text
+ operator: 8.51 kops/s | 117.55 µs/run ±0.4% (3440 runs, 40 samples)
```

- `8.51 kops/s`: the metric, runs per second here (throughput when the
  benchmark has a `size`).
- `117.55 µs/run`: the representative time of one run, by default the mean
  of the batch samples without the slowest 10% (see
  [How microbench measures](how-it-works.md)).
- `±0.4%`: the 95% confidence margin of the time, shown only for a
  measurement pooled from two or more processes (`--processes`, or
  `--full`): the true time per run is within about 0.4% of it. Tables
  show the same margin after each cell's value. Above a few percent, close
  other programs and run again, or pool more processes.
- `3440 runs, 40 samples`: runs are grouped into batches, and each batch is
  timed as a whole and gives one sample.
- `2 outliers`, when there are any: samples more than 1.5 interquartile
  ranges outside the middle half (Tukey's fences). For information only; a
  few are usual, from garbage collection or other programs.

## Comparing with a saved run

`--baseline=FILE` adds a table of changes:

```text
Benchmark                              Before     After      Change  Verdict
Join 1000 words / StringBuffer / Rate  20.27 µs   20.38 µs   +0.5%   unchanged
Join 1000 words / join / Rate          9.14 µs    9.13 µs    -0.1%   unchanged
Join 1000 words / + operator / Rate    278.56 µs  275.28 µs  -1.2%   unchanged

3 unchanged; geomean -0.3% over 3 cells
```

- **Before / After** are times per run, so lower is better and `+` means
  slower.
- **Verdict** is `regression` (slower), `improvement` (faster) or
  `unchanged`. A change counts only if it is bigger than the threshold (5%
  unless you pass `--threshold`) and passes the significance check when both runs have enough samples. `added` and
  `removed` mark benchmarks found in only one of the runs.
- **geomean** ends the summary: the geometric mean change of time over the
  cells measured in both runs, when there are two or more. It answers "is
  the run as a whole faster?"; the verdicts still come from each cell.
- Any regression makes the program exit with code 1, which fails a CI job.
- A `Warning:` line after the summary means the two runs used a different
  runtime, Dart version or operating system, so their times are not
  comparable.
- A `Note:` line names the commits measured, when known, and a change of
  microbench version (major.minor), which may measure differently.

## When the run stops with an error

```text
ResultMismatchError: "join with spaces" returned word0 word1 word2 ...,
but "join" returned word0word1word2 ...
```

You ran with `--verify` and two benchmarks in a suite returned different
results. Fix the one that is wrong, or leave out `--verify` if the results are
meant to differ.

[All guides](README.md) · Next: [Writing good benchmarks](writing-benchmarks.md)
