# microbench guides

New to microbench? Start at the top and read the first two guides in order.
After that, pick the how-to for the task in front of you, and read the
concepts guide when you want to know why the numbers can be trusted.

| Section     | Guide                                                                   | What you will learn                                                                      |
| ----------- | ----------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Get started | [Your first benchmark](getting-started.md)                              | Install, write a suite of benchmarks, run it, and read the table.                        |
| Get started | [Reading the results](reading-results.md)                               | Every number, ratio, mark and warning in the output.                                     |
| How-to      | [Writing good benchmarks](writing-benchmarks.md)                        | What to put inside the timer, setup, sizes, several inputs per row, async code, classes. |
| How-to      | [Running benchmarks](running-benchmarks.md)                             | The runner, run lengths, filters, targets (JIT, AOT, JS, Wasm) and output formats.       |
| How-to      | [Regressions and CI](regressions-and-ci.md)                             | Save a baseline, catch slowdowns, and fail a CI job on a regression.                     |
| How-to      | [Custom tables and reports](custom-reports.md)                          | Build multi-table reports, custom renderers, and report files.                           |
| How-to      | [Benchmarking in a Flutter app](flutter.md)                             | Measure a profile build on a device, and why debug builds mislead.                       |
| How-to      | [Migrating from benchmark_harness](migrating-from-benchmark-harness.md) | Run `benchmark_harness` code by swapping one import, then port it to microbench's API.   |
| How-to      | [Migrating to 0.10](migrating-to-0.10.md)                               | Replace the names 0.10 renamed and the features it removed.                              |
| Concepts    | [How microbench measures](how-it-works.md)                              | The measurement engine, and how it keeps results accurate and repeatable.                |
| Concepts    | [How microbench compares](comparison.md)                                | What benchmark_harness, bench_press and microbench each do, with sources.                |
