# microbench guides

Read them in order, from your first benchmark to how the numbers are made,
or jump to the question that brought you here.

| Level | Guide | What you will learn |
| --- | --- | --- |
| Beginner | [Your first benchmark](getting-started.md) | Install, write a group of benchmarks, run it, and read the table. |
| Beginner | [Reading the results](reading-results.md) | Every number, ratio, mark and warning in the output. |
| Intermediate | [Writing good benchmarks](writing-benchmarks.md) | What to put inside the timer, setup, sizes, several inputs per row, async code, classes. |
| Intermediate | [Running benchmarks](running-benchmarks.md) | The runner, run lengths, filters, targets (JIT, AOT, JS, Wasm) and output formats. |
| Advanced | [Regressions and CI](regressions-and-ci.md) | Save a baseline, catch slowdowns, and fail a CI job on a regression. |
| Advanced | [Custom tables and reports](custom-reports.md) | Build multi-table reports, custom renderers, and report files. |
| Advanced | [How microbench measures](how-it-works.md) | The measurement engine, and how it keeps results accurate and repeatable. |

Coming from `benchmark_harness`?
[Migrating from benchmark_harness](migrating-from-benchmark-harness.md) maps
its classes and hooks to microbench in a few minutes.
