# How microbench measures

A microbenchmark can be wrong in many quiet ways: the compiler deletes the
work, the clock costs more than the code, the code is still being compiled,
one variant gets better machine code than another, or the machine gets
busy halfway through. This guide walks through each problem, what
microbench does about it, and the measurements that show it works. You do
not need any of it to use microbench; read it to know when to trust a
number, and how far.

## The life of a comparison

Every comparison, whether from `group`, `compare`, `matrix`,
`runComparison` or `measureDiff`, measures its benchmarks together, in
these steps:

1. **Open.** Each benchmark's `setup` runs, then one call of `run`. That
   first result is kept for `--verify`, and tells a closure that returns a
   `Future` to be awaited from then on.
2. **Verify.** With `--verify`, every first result is compared with the
   first benchmark's, before any time is spent warming up.
3. **Warm up**, in turns, until each benchmark stops getting faster.
4. **Measure** a fixed number of timed batches per benchmark, in rounds
   that alternate their order.
5. **Close.** Every `teardown` runs, even if a run threw.
6. **Summarize** each benchmark's batches into one `Measurement`, rank the
   cells, and test whether differences are real.

The rest of this guide explains steps 3 to 6.

## Keeping the work alive

An optimizing compiler removes code whose result is never used. A
benchmark of `() { list.reduce(max); }` can end up timing an empty loop.

microbench stores every run's return value in a variable that the compiler
must assume is read later, and reads it once at the end. So **return the
result** of the work, as every example does, and the compiler cannot prove
the work useless. (A benchmark that returns nothing is still timed; it is
just up to you that its work has an effect.)

## Timing batches, not calls

Reading the clock takes time, and clocks tick coarsely: 100 ns on Windows,
and as much as 1 ms in some browsers. A call that takes 20 ns cannot be
timed by itself.

So microbench times **batches**: it reads the clock, calls `run` _n_ times
in a plain loop, reads the clock again, and divides. The loop adds about
one call's overhead per run, the same for every benchmark. Batches are
sized to fill `batchTarget` (50 ms by default), which makes the clock's
error negligible. If a batch still times as zero on a coarse clock, it
grows instead of being recorded.

A batch is also long enough to include its share of garbage collection: a
benchmark that allocates pays for collecting what it allocates, as it
would in a real program. The longer the batch, the more evenly that cost
spreads over the samples, and the less the choice of statistic matters:
on a codec library's UTF-8 rows, the trimmed mean sat 0.49% from the mean
in a typical cell with 10 ms batches, 0.27% with 50 ms and 0.08% with
200 ms. 50 ms batches also drifted least between runs (0.96% typical, 3.3%
for 90% of cells, against 1.39% and 7.4% with 10 ms), so they are the
default. `--batch=MS` sets another length.

## Warming up until the code stops getting faster

Dart code gets faster as it runs. On the JIT (`dart run`), code first runs
unoptimized, then is optimized once it is hot, sometimes more than once.
Even AOT code gets faster as caches and branch predictors warm up. Timing
too early measures the compiler, not your code; this is the most common
reason two runs of the same benchmark disagree.

Warmup has two parts:

1. **Calibration.** Batches of 1, 2, 4, 8, ... runs, until one batch fills
   `batchTarget`. The clock is read once per batch, so even a run of a few
   nanoseconds is sized correctly.
2. **Convergence.** Full batches, until the per-run time has not improved
   by more than 0.2% for four batches in a row, and at least `warmup` (100
   ms by default) has passed. If the code keeps getting faster, warmup
   continues up to 2 s past `warmup`.

The fastest per-run time seen sizes the measured batches.

A run that takes longer than warmup could ever last (`warmup` plus 2 s)
skips it: its first run, the one `verify` checks, is its warmup, and none
of its batches is thrown away (see below). One call of a slow competitor,
40 s on a 1 MB input, is warm after the first, and warming up and
settling had cost it two more calls before its first sample.

## Treating every benchmark alike

On the JIT, the code that times a benchmark is compiled with knowledge of
the benchmarks it has called. If two benchmarks share a timing loop, the
JIT may inline one into the loop and call the other, and give identical
code different speeds. In microbench's own measurements, two benchmarks
with identical code differed by 15 to 23%, always in favor of the one
listed second, depending only on their order.

microbench prevents this in three ways:

- **One loop for all.** Every benchmark is timed by the same loop, in
  warmup and in measuring alike, so no benchmark gets a loop of its own
  that was optimized for it.
- **Megamorphic call sites.** Before any benchmark runs, the loop calls
  several internal do-nothing benchmarks. That gives its call to `run`
  more receivers than the JIT inlines for, so it calls every benchmark the
  same way, through a normal virtual call. This is how AOT code calls them
  anyway.
- **Warmup in turns.** The benchmarks of a comparison warm up one batch at
  a time, in turn, so the JIT sees all of them before it optimizes
  anything.

After warmup, one batch per benchmark is run and thrown away, so any code
that a later benchmark's warmup caused to be recompiled has settled before
the first sample.

## Taking turns

Machines drift: a CPU heats up and slows down, a background task starts,
the laptop changes power mode. If A were measured entirely before B, the
drift would show up as a difference between A and B.

So the samples of a comparison are split into `rounds`. Each round takes an
equal share of every benchmark's samples, and rounds alternate the order:
A B C, then C B A, then A B C. Slow drift then affects every benchmark
alike.

The number of samples is fixed (40 by default), so every run of a
benchmark has the same statistical weight. For a benchmark whose single
run is longer than a batch, each sample is one run, and `duration` (2 s by
default) caps the time per benchmark, with at least one sample per round.

| Preset       | Warmup (at least) | Batch | Samples | Rounds | Cap for slow runs |
| ------------ | ----------------: | ----: | ------: | -----: | ----------------: |
| `--quick`    |             20 ms |  5 ms |      12 |      2 |             0.5 s |
| default      |            100 ms | 50 ms |      40 |      4 |               2 s |
| `--full`     |            500 ms | 50 ms |     120 |      8 |              10 s |

Measured in several processes (`--processes`), each process takes its
share: with `--full`, 40 samples in 3 rounds, with a cap of 3.3 s.

## Summarizing: the trimmed mean

Each sample is the per-run time of one batch, and two things make a batch
slower than the bare work:

- **Interference**: an interrupt, a context switch, another process on the
  same core. It is not the code's cost and changes from run to run.
- **Costs the code causes**, above all garbage collection. A collection
  lands in some batches and not others, especially when a batch is a
  single long run. Users pay it.

The timer cannot tell the two apart. Over many calls a program pays the
mean time per call, collections included, but the plain mean also counts
every bit of interference. So by default the reported time,
`runtimeMicros`, is the **trimmed mean** (`Statistic.trimmedMean`): the
mean of the samples without the slowest 10%. It drops the worst
interference and keeps most of a cost that slows many batches; a cost that
slows fewer than one batch in ten is dropped with the interference.

### Choosing another statistic

`--statistic=` (or `BenchmarkOptions.statistic`) picks another summary.
The table compares them over 213 cells of a codec library's suite, run
three times (AOT, x64):

- **Drift**: how far a cell moved between runs. Lower is steadier.
- **Slow end kept**: on the 143 cells whose mean was more than 3% above
  their `p10`, how much of that gap the statistic counts: 0% reports the
  same as `p10`, 100% the same as the mean. Higher is closer to what a
  program pays.

MAD is the median absolute deviation from the median.

| Statistic                | Reports                             | Drift: typical / 90% of cells / worst | Slow end kept: typical / lowest quarter |
| ------------------------ | ----------------------------------- | ------------------------------------: | --------------------------------------: |
| `trimmed-mean` (default) | mean of all but the slowest 10%     |                  0.84% / 4.4% / 14.4% |                               53% / 36% |
| `p10`                    | the 10th percentile                 |                   0.61% / 2.6% / 8.3% |                                 0% / 0% |
| `median`                 | the middle sample                   |                  0.67% / 4.0% / 12.2% |                               42% / 24% |
| `fenced-mean`            | mean within 5 MADs above the median |                  0.68% / 4.1% / 10.5% |                               47% / 21% |
| `iq-mean`                | mean of the middle half             |                  0.75% / 4.1% / 12.1% |                               50% / 27% |
| `hodges-lehmann`         | median of all pairwise averages     |                  0.79% / 4.5% / 11.8% |                               60% / 32% |
| `mean`                   | mean of every sample                |                  1.23% / 7.8% / 31.5% |                             100% / 100% |

What the numbers say:

- **`p10`**, the default before 0.6.0, is the steadiest but measures the
  code at its best, which no program sees on average. Where batches split
  into those with and without a collection, it was even the least steady:
  over five runs of UTF-8 decoding, 12% drift for 90% of the cells, against
  6-7% for every other statistic.
- **`median`, `fenced-mean` and `iq-mean`** land about halfway. The fenced
  mean drops more than its name suggests: when most batches agree closely,
  its fence is narrow and leaves out a whole group of batches that each hit
  a collection.
- **`trimmed-mean`** keeps the most of the slow end in the cells where the
  others keep least (36% in the lowest quarter), for a little more drift.
  `hodges-lehmann` keeps more in a typical cell but less in those.
- **`mean`** keeps everything but drifts too much to compare runs.

No statistic can separate a collection from interference that looks the
same. The choice moves only benchmarks whose samples spread; on steady
code they all agree within a fraction of a percent. Whether two results
differ significantly does not depend on it (see the next section). Saved
results record their statistic, so a `--baseline` summarized another way
is summarized again from its samples before comparing.

## How precise: the confidence margin

A cell measured in two or more processes shows its time with a margin,
such as `4 Gbps ±0.5%`: a 95% confidence interval of the time per run
(`Measurement.marginMicros`).

Most of the difference between two runs of a benchmark comes from the
process itself: how its code and data happened to be laid out in memory,
how it was compiled, which core it ran on. A margin computed from the
batches of one process cannot see any of that. On a codec library's UTF-8
rows, a batch bootstrap of one process gave margins of ±0.06% in a typical
cell, yet another run's time fell inside them only 22% of the time. So a
cell from a single process shows no margin at all, rather than a falsely
precise one.

With several processes, the margin comes from a two-level bootstrap that
assumes nothing about how the samples are distributed: 1000 times, the
processes are drawn again with replacement, and within each drawn process
its rounds; the middle 95% of the statistics of those draws is the
interval. The draws use a fixed seed, so the same samples always give the
same margin, on every platform. Pooling 3 processes, it was ±0.53% in a
typical cell, and another run's time fell inside it 77% of the time, close
to the 83% a correct 95% interval gives when both runs are noisy.

The spread between batches is kept too: `relativeDeviation`, the median
absolute deviation from the median sample, says how far a typical batch
strayed. When it exceeds 10%, the table warns that the machine was busy:
run again before relying on the result.

## Repeating in other processes

`--processes=N` measures the program in N processes, one after another,
and pools their samples into one result per cell, as JMH does with its
forks. The program runs itself again N-1 times with the same options, each
saving its results, then measures in its own process and adds every other
process's samples to each cell before summarizing it. Only this last
process writes tables and files, so text a program writes between its
tables stays where it was.

With `--full`, the default is 3 processes; otherwise 1. The processes
split the samples, rounds and time cap between them, so a pooled cell has
as many samples as one process would have taken (120 with `--full`),
in about the same time. Most of the difference between runs comes from the
process itself, not from too few samples in one: on a codec library's
UTF-8 rows, 3 processes of 40 samples drifted between runs as little as 3
of 120. A pooled cell reports a confidence margin, which widens when the
processes disagree. Runs saved separately, perhaps on
different days, pool the same way with
`dart run microbench pool run1.jsonl run2.jsonl --out=BENCHMARK.md`.
`--processes` needs a native runtime: a program on the web measures in one
process.

The processes run one after another, never at once, and none is pinned to
a core. On an 8-core machine, cells that allocate a lot (decoding 1 MB into
a new buffer) measured 30–40% slower with 3 processes at once, and 22%
slower in a single process pinned to one core, while noise moved them less
than 3%. The garbage collector works on helper threads that use the spare
cores; take those away, with other processes or a pin, and a cell measures
the contention instead of the code. The ratios between libraries moved by
up to 30% with it.

## Deciding whether a difference is real

Two benchmarks rarely measure exactly the same. A table always shows the
ratio to the baseline, and nothing only when it is 1 to two decimals; the
95% margins tell how much of a small ratio may be noise. To tell a real
difference from noise, microbench compares the two sets of samples with a
**Mann-Whitney U test**, which assumes nothing about their distribution.
Its result is in `ComparisonCell.isSimilar` (at the 5% level, `alpha`),
for reports of your own.

A regression check (`--baseline` or `diff`) uses the test, and reports a
change only when it is both significant and larger than the threshold (5%
by default). Small but real changes are not regressions,
and large but noisy ones are not either.

Saved runs record the runtime, Dart version, operating system and
processor count. `diff` warns when two runs differ in any of them, because
their times are not comparable.

## The evidence

How do we know this works? With **twins**: two benchmarks with identical
code in different classes. A correct harness must measure them the same.
Each experiment ran one program per measurement, many times, and reports:

- **twin bias**: the average |difference| between the twins in one run;
- **run-to-run**: how much one twin's result varies between processes
  (coefficient of variation);
- **wall time**: how long the whole program took.

The workloads were a 16-element sum (tiny, about 20 ns), a 1000-element
sum (loop), building a 256-element list (alloc, with garbage collection)
and sorting 20000 integers (slow, about 1 ms). In "pair" runs the twins
are alone; in "suite" runs three unrelated benchmarks sit between them.

Each cell compares microbench 0.4.0 with this version, on the default
preset, on one Windows desktop (10 processes per AOT cell, 8 per JIT cell).

**Native code (AOT, the default target)**

| Workload     |     Twin bias |    Run-to-run |     Wall time |
| ------------ | ------------: | ------------: | ------------: |
| pair, tiny   | 0.07% → 0.01% | 0.05% → 0.02% | 1.6 s → 1.1 s |
| pair, loop   | 0.03% → 0.02% | 0.04% → 0.16% | 3.6 s → 1.2 s |
| pair, alloc  | 0.06% → 0.08% | 0.20% → 0.26% | 3.2 s → 1.1 s |
| pair, slow   | 0.17% → 0.46% | 0.14% → 0.39% | 4.0 s → 1.2 s |
| suite, tiny  | 0.03% → 0.03% | 0.03% → 0.52% | 4.8 s → 2.7 s |
| suite, loop  | 0.02% → 0.02% | 0.02% → 0.15% | 6.9 s → 2.9 s |
| suite, alloc | 0.11% → 0.09% | 0.18% → 1.58% | 6.5 s → 2.9 s |
| suite, slow  | 0.11% → 0.48% | 0.40% → 0.23% | 7.2 s → 2.8 s |

On native code both versions are fair: identical code measures the same
to within half a percent. This version takes a fixed 40 samples instead of
about 70, so it finishes 1.5 to 3 times sooner, and one process's result
varies a little more from the next one's, still under 2%. Use
`--full` (120 samples) when that matters.

**The JIT (`--target=jit`, or `dart run`)**

| Workload     |     Twin bias |   Run-to-run |     Wall time |
| ------------ | ------------: | -----------: | ------------: |
| pair, tiny   |  21.5% → 0.8% |  0.8% → 1.7% | 1.5 s → 1.1 s |
| pair, loop   |  23.2% → 0.2% |  4.6% → 0.5% | 4.0 s → 1.1 s |
| pair, alloc  | 13.1% → 14.3% |  8.3% → 8.3% | 3.1 s → 1.2 s |
| pair, slow   |   0.7% → 0.1% |  2.6% → 0.7% | 4.1 s → 1.4 s |
| suite, tiny  |  14.2% → 0.3% | 10.8% → 3.5% | 3.9 s → 2.9 s |
| suite, loop  |   1.1% → 0.1% |  0.2% → 1.7% | 6.4 s → 2.7 s |
| suite, alloc |   2.8% → 0.3% |  1.4% → 0.6% | 5.8 s → 2.8 s |
| suite, slow  |   4.2% → 0.1% |  1.0% → 3.3% | 7.1 s → 3.0 s |

On the JIT, 0.4.0 could report identical code as 20% apart; this version
measures twins within 1%, with one exception. The "alloc" twins each pass
their own closure to `List.generate`, and the call inside `List.generate`
is shared by both. The JIT can then specialize that library code for
whichever twin it sees first, as it would in a real program. That is a
property of the code being measured, which no harness can undo without
changing it, and why microbench measures native code by default.

## What microbench cannot do for you

- **Choose the operation.** It measures what `run` does. Whether that is
  the right question is up to you; see
  [Writing good benchmarks](writing-benchmarks.md).
- **Quiet the machine.** Close what you can, and plug in a laptop. The
  trimmed mean drops the slowest batches and `--processes` averages over
  separate processes, but neither can remove all interference.
- **Speak for other targets.** JIT, AOT, JavaScript and WebAssembly
  results are measured separately and never comparable with each other.
- **Speak for other inputs.** A ranking on one input size can reverse on
  another; measure the sizes you care about.

[All guides](README.md)
