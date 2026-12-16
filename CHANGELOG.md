# _next_

A run of several programs keeps every program's results in `--save`,
`--update` and `--out`, `--baseline` compares each program with its own,
`--processes` and `--baseline` work on the `js` and `wasm` targets, and a
terminal shows the tables in a box with colors.

- 🔧 **Improvements**
  - On a terminal, the tables show in a box with colors, like the progress
    panel: bold numbers with grey units, margins yellow above 2%, green and
    red ratios and a star on the best cell. `RichRenderer` draws them, and
    `--format=rich` picks it. It is the default when standard output is a
    terminal with ANSI escapes, `TERM` is not `dumb`, the `CI` variable is
    not set, and neither `--format` nor `--out` names a format; elsewhere
    the default stays `text`, which `--format=text` also picks. `NO_COLOR`
    keeps the box without colors, and a table wider than the terminal is
    written as text. The runner passes its terminal's width and `NO_COLOR`
    to a program on the `js` and `wasm` targets. A `compareTable` that
    writes to an `out:` of its caller's gets text unless it is given
    `renderer:`.
  - `--processes` (and `--full`, which measures in 3) works on the `js` and
    `wasm` targets. A program on the web cannot start itself again, so it
    measured in one process, and V8 can run a whole process in a slower
    mode. The runner now runs the program once per process and pools their
    samples, as a native program does itself, with the same progress
    display. It shows the pooled tables in the format of `--format` or the
    first `--out`, writes `--save` and `--out` from them, in built-in
    formats only, and leaves out the text the program prints between its
    tables.
  - `--baseline` works on the `js` and `wasm` targets. A program on the web
    cannot read files, so it refused the option. The runner now reads the
    file before the program starts, has the program save its tables, and
    compares them, pooled or not, as a native program does: it shows the
    changes and fails the run on a regression. A missing or unreadable file
    stops the run before anything is compiled. `--update` still needs a
    native target, and `--list` on the web ignores both, as it does on a
    native one.
  - Every table the runner measures records its program, by its path in
    the project, so `--baseline` and `--update` find a program's own
    tables in a file of several programs. In a file saved before, they use
    the tables of the titles the program measures. A program started
    without the runner has no name, so it refuses to `--update` a file of
    several programs.
  - `microbench diff` over a file of several programs matches each cell
    within its program, and starts its label with the program's path.
  - In AOT code, one aligned loop times every batch of a sync benchmark.
    The compiler had copied it into some callers, so warmup and the rounds
    timed with different copies, and the time it adds to a run depended on
    where each copy landed: an empty run took 1.35-1.54 ns between builds,
    and now 1.36.
  - A closure benchmark (`benchmark`, `SyncBenchmark.from`) costs one call
    a run, like a `SyncBenchmark` subclass, instead of two: the closure is
    called from its own timing loop, not through `run`. An empty closure
    took 2.42 ns a run in AOT code, and now 1.32, the same as an empty
    class.
- 🐛 **Fixes**
  - `dart run microbench --save=FILE` over several programs (several paths,
    or a folder such as the default `benchmark/`) kept only the last
    program's tables, since each program wrote FILE afresh. The runner now
    saves every program's tables in FILE, in the order they ran.
    `--update=FILE` likewise kept only the last program's tables: it now
    keeps the tables of every program, and each program measures and
    replaces only its own. `--out=FILE` kept only the last program's
    report: the runner now writes it from all the tables after the last
    program, in a built-in format, without the text the programs print
    between their tables. Its `Measured on` line names the largest peak
    memory of the programs, not the last one's.
  - `--baseline=FILE` compared each program with every table of FILE, so
    the rows of the other programs showed as removed and its own as added.
    Each program now compares only with its own tables.
  - `--baseline` wrote its comparison as text after the report, whatever
    its format, so with `--format=json` or `csv`, or a first `--out` file
    in such a format, the report no longer parsed. After a report in a
    format other tools read, the comparison now goes to standard error,
    as text. A Markdown report gets it as a Markdown table.
  - `--save`, `--update` and `--out` with several targets
    (`--target=jit,aot`) kept only the last target's tables. The runner now
    refuses them with exit code 64: save each target in a run of its own.

# 0.10.2

- 🐛 **Fixes**
  - The `rich` progress panel lists fewer benchmarks on a short terminal,
    with the count of the others, instead of switching to one line when a
    suite of many benchmarks starts.

# 0.10.1

Restores the README demo and links on pub.dev.

- 📝 **Documentation**
  - Restored the benchmark demo and links to the guides, examples, and license
    on the pub.dev README.

# 0.10.0

Clearer names, standard units and options, and a leaner API: `runMain` is
now `microbench`, `group` is `suite`, throughput reads `MB/s`, options have
short forms, suites take hooks, `report` writes a saved run again, web
targets save, and `compare`, `matrix`, the `pool` command and rarely used
options and statistics are gone.
[Migrating to 0.10](guides/migrating-to-0.10.md) maps every change.

- 💥 **Breaking Changes**
  - Renamed, with no aliases: `runMain` -> `microbench`, `group` ->
    `suite`, `runComparison(groups:)` -> `compareTable(suites:)`,
    `BenchmarkOptions` -> `MeasureOptions`, `BenchmarkSettings` ->
    `RunSettings`, `measureRate` -> `report`, `measureDiff` ->
    `compareWith`, `OutputMismatchError` -> `ResultMismatchError`,
    `Measurement.rate` -> `runsPerSecond`, `Measurement.speed` ->
    `throughput`, `parseComparisons` -> `Comparison.parseAll`,
    `ComparisonGroup` -> `ComparisonSuite`, `Comparison.groups` and
    `groupHeader` -> `suites` and `suiteHeader`, `TableRenderer` ->
    `Renderer` (its `group` method -> `suite`), `TextTableRenderer`,
    `MarkdownTableRenderer`, `HtmlTableRenderer` and `JsonTableRenderer`
    -> `TextRenderer`, `MarkdownRenderer`, `HtmlRenderer` and
    `JsonRenderer`, `ratioText` -> `formatRatio`, and
    `environmentSummary` -> `describeEnvironment`. A file that imports
    both microbench and `package:test` no longer needs to hide `group`.
  - Saved runs write `suites` and `suiteHeader` instead of `groups` and
    `groupHeader`. Runs saved by 0.9 still load, so `--baseline`,
    `--update` and `microbench diff` accept them; your own tools that read
    the JSON must read the new keys. Messages say "suite" for "group".
  - `compare` and `matrix` are removed. Declare rows with `suite` and
    `benchmark` (with `column:` for one column per input), or call
    `compareTable` when the program needs the table:
    `compare('Join', {'join': f})` ->
    `compareTable(columns: ['Rate'], metric: Metric.rate, suites: {'Join': (_) => [SyncBenchmark.from('join', f)]})`.
  - The `microbench pool` command is removed: `--processes=N` pools the
    processes of one run, and `microbench report` writes a saved run
    again. `--merge=pool` is removed too, so `--update` always replaces the
    suites it measures again.
  - The `iq-mean`, `hodges-lehmann` and `fenced-mean` statistics are
    removed; use `trimmed-mean` (the default), `median`, `p10` or `mean`.
    A run saved with one of them loads summarized again from its samples
    by the trimmed mean.
  - `--batch` is removed; set `MeasureOptions.batchTarget` in code.
  - `--progress=line` is removed. `auto` now shows `plain` on a terminal
    without ANSI escapes or with `TERM=dumb`, and `rich` shows one line
    when the terminal is too short for its panel.
  - `measureAll`, `deepEquals`, `mannWhitneyP`, `poolComparisons`,
    `currentEnvironment` and `detectRuntime` are no longer exported: the
    tables measure, verify and test the samples themselves, and a table's
    `environment` holds the runtime.
  - Throughput reads in bytes per second with decimal prefixes
    (`852 MB/s`), as Go's `testing` package and OpenSSL print it, instead
    of bits per second (`6.82 Gbps`). `--units=bits` writes bits again, as
    `6.82 Gbit/s`. `formatBitRate(x)` is now
    `formatByteRate(x, ByteUnits.bits)`.
  - Times read `µs` instead of `us`, rates `8.57 kops/s` instead of
    `8.57K ops/s` (`formatCount` writes a lowercase `k`), and `formatSize`
    writes `1.5 KiB` instead of `1.5KB`. Rates and sizes keep 3
    significant digits, so 0.9's `22.47 Mbps` reads `22.5 Mbit/s` with
    `--units=bits`, and `formatSize(133575803)` is `127 MiB`. Column labels
    made with `formatSize` change too, so a saved run's cells under the old
    labels no longer match them.
  - `compareTable` writes text by default, like declared suites and as the
    `--format` help said. For Markdown, pass
    `renderer: MarkdownRenderer()`, `--format=md` or `--out=FILE.md`.
  - `--update` refuses a file saved by another major or minor version of
    microbench, such as one saved by 0.9, which may measure differently;
    `--force` mixes them anyway.
  - Reports end with notes on how the run differs from a release build:
    a run on the JIT, or with asserts on, prints a `Note:` line before the
    `Measured on` line, which now also names the program's peak memory.
    Tests that compare a whole report see both.
- ✨ **New**
  - Options have short forms (`-q`, `-p 3`, `-f`, `-b`, `-s`, `-o`, `-t`,
    `-h`), take their value after `=` or a space (`--processes 3`), and a
    mistyped one is named with the closest match:
    `unknown option --proceses; did you mean --processes?`.
    `dart run microbench help` lists them by section.
  - `--samples=N` and `--warmup=MS` replace the preset's sample count and
    least warmup; `--samples` counts the samples of all processes. Also new:
    `-V, --version`, and `--target=all` for `jit`, `aot`, `js` and `wasm`.
  - `-o, --out` repeats: each file takes the format `--format` or its
    extension names. The first is written as the run goes, the others when
    it ends.
  - The runner refuses a project that resolves a microbench of another
    major and minor version, whose programs may not read its options, and
    says to run the project's own `dart run microbench`. This matters for
    a runner installed with `dart pub global activate`.
  - `setup`, `teardown`, `setupAll` and `teardownAll` declare hooks for
    every benchmark of the enclosing `suite`, nested suites included, or of
    the whole program outside any suite. `setup` and `teardown` run around
    each benchmark, outer suite first; `setupAll` runs once before the
    first benchmark of its suite is measured, and `teardownAll` once after
    the last. None of them is timed.
  - `--units=si|iec|bits` and `--time-unit=auto|ns|us|ms|s`
    (`RunSettings.units` and `timeUnit`) write tables in other units:
    `813 MiB/s`, `6.82 Gbit/s` or every time in nanoseconds.
    `Metric.inUnits` and `Comparison.inUnits` do the same in code, and
    `Metric.timePer('B')` shows the time of one unit of the size, such as
    `1.17 ns/B`. Saved runs keep bytes per second and microseconds.
  - `consume(value)` keeps a value from being optimized away where `run`
    cannot return it, as in `benchmark('forEach', () => list.forEach(consume))`.
  - `microbench report run.jsonl` writes a saved run again without
    measuring it: in another `--format`, `--units` or `--time-unit`, and
    to each `-o` file in the format its extension names.
  - `microbench diff --format=md` writes the changes as a Markdown table
    for a pull request comment, and `--format=json` for other tools
    (`BenchmarkDiff.renderMarkdown` and `toJson`). `-o FILE` also writes
    them to a file.
  - The `js` and `wasm` targets save: a program on the web prints the
    files `--save` and `--out` name, and the runner writes them. On the
    web, `--baseline` and `--update` now say that they need a native
    runtime.
  - Saved runs keep the `> Measured on` line, so a report written from
    one later names the machine that measured it. They also record the
    microbench version, whether asserts were on, the timer's resolution,
    the program's peak memory on the VM (`peakRss`, the largest of all
    `--processes`), and the commit measured: in a git checkout the runner
    passes the hash of `HEAD`, with `+dirty` for changed files, in
    `MICROBENCH_COMMIT`. Each table writes `"schema": 1`, and a file of a
    newer schema is refused with a request to update microbench.
    `microbench diff` and `--baseline` print the commits and a change of
    version as `Note:` lines.
  - `-l, --list` prints the `title / suite / row` of each row `--filter`
    matches and measures nothing, so a filter can be checked before a long
    run.
  - `Comparison.notes` (`Ran on the JIT`, `Ran with asserts on`) is kept
    apart from `Comparison.warnings` and never fails a run. Renderers
    print notes with `Renderer.notes`.
  - A new warning names a cell timed in batches shorter than 100 steps of
    the timer, whose time may be off by more than 1%. `--fail-on-warning`
    exits with code 1 when a table has a warning, for a program and for
    `microbench report`.
  - `Measurement.outliers` counts the samples outside Tukey's fences, and
    the one-line summary shows them (`40 samples, 2 outliers`).
  - `--format=gobench` (`GoBenchRenderer`) writes the format of Go's
    `testing` package, one line per sample, for `benchstat` and services
    that read it. `--format=csv` (`CsvRenderer`), or an `--out` file
    ending in `.csv`, writes one line per cell in base units.
    `microbench report` takes both, so a saved run converts without
    measuring again.
  - `dart run microbench init` writes a first benchmark,
    `benchmark/example_benchmark.dart`, and prints the commands to run
    next. It never writes over a file or edits `pubspec.yaml`. When the
    runner finds no benchmarks, it now points to `init`, or, for a folder
    of programs not named `*_benchmark.dart`, to running one by its path.
  - `package:microbench/harness.dart` is a drop-in for
    `package:benchmark_harness`: change the import, and `BenchmarkBase`,
    `AsyncBenchmarkBase` and the emitters run as before, measured by
    microbench and still printing `Name(RunTime): X us.`. `--quick` and
    `--full` set how long they measure.
  - A table whose rows appear in two or more suites ends with each row's
    geometric mean ratio to the baseline, such as
    `Geomean vs baseline: crypto 1.75x slower (14 cells)`
    (`Comparison.geomeans`). The summary of `microbench diff` and
    `--baseline` ends with the geometric mean change of time, such as
    `geomean -2.1% over 14 cells` (`BenchmarkDiff.geomean`, and `geomean`
    in its JSON).
- 🔧 **Improvements**
  - `--update=FILE` saves the merged run back to FILE; `--save` is needed
    only to save it elsewhere.
  - New guides: [Benchmarking in a Flutter app](guides/flutter.md), on
    measuring a profile build on a device, and
    [How microbench compares](guides/comparison.md) with benchmark_harness
    and bench_press. The README shows how to install the runner with
    `dart pub global activate microbench`, and the libraries that use it.
- 🐛 **Fixes**
  - A Flutter profile build was reported as `jit`, with the note that it
    ran like a debug build: Flutter sets `dart.vm.profile` there, not
    `dart.vm.product`. It now reports `aot`.
  - The `js` target on Node timed in steps of 1 ms, so each batch could be
    off by up to 1 ms: dart2js's `Stopwatch` reads `performance.now()` only
    through a browser's `window`. The runner now defines `window`, so runs
    time in steps of 1 µs. The `wasm` target was not affected.
  - A program that measures a `SyncBenchmark` itself, with `measureSync`,
    `measure` or `report`, no longer measures it twice when progress is
    shown: counting the cells first measured it too.
  - When the progress panel did not fit the terminal and showed one line
    instead, erasing that line moved the cursor up as many lines as the
    line had characters, over earlier output. It now erases only the line.

# 0.9.2

Decoders measured with `runMain` no longer run up to 3x slower in native
code, and reports no longer name the processor's model.

- 🐛 **Fixes**
  - A program that calls `runMain` no longer compiles its decoders into
    slower native code, as it could since 0.9.0: Base-16 decoding measured
    2-3x slower in AOT. Reading the processor's model with
    `Process.runSync` caused it, so the `> Measured on` line and
    `environmentSummary()` now start with the number of logical processors
    and leave out the model. A benchmark program that calls
    `Process.runSync` itself can slow its decoders the same way.

# 0.9.1

Every row shows its ratio to the baseline again, even `1x`, and `--filter`
ignores case.

- 🔧 **Improvements**
  - A row whose ratio to the baseline rounds to 1 at two decimals shows it
    again instead of nothing: `🔺1x` or `🔻1x` in Markdown and HTML,
    `(1x faster)` or `(1x slower)` in text, and `1× faster` or `1× slower`
    in the progress panel.
  - `--filter` ignores case: `--filter=utf8` also matches a row named
    `UTF8`.

# 0.9.0

`--update` measures again only part of a saved run, and Markdown and HTML
reports name the machine they were measured on.

- 💥 **Breaking Changes**
  - A class that implements `TableRenderer`, instead of extending it, must
    add the new `trailer`.
- ✨ **New**
  - `--update=FILE` measures again only the groups `--filter` matches and
    those FILE lacks, keeps FILE's cells for the other groups, and writes
    the whole report, the program's own text included. `--save=FILE`
    writes the merged run back. A group is always measured whole, so its
    rows still compare fairly; groups the program no longer has are
    dropped. `--merge=pool` pools a group's new samples with the saved ones
    instead of replacing them. FILE must come from the same runtime, Dart
    version, operating system and processor count, unless `--force` is
    given.
  - Every cell records when it was measured: `measuredAt` in the JSON of
    `--save`, and `Measurement.measuredAt`. `microbench diff` and
    `--baseline` count the cells with the same time in both runs (the ones
    `--update` kept) as "not measured again"; `BenchmarkChange.isKept`
    tells them apart.
  - A Markdown or HTML report that `runMain` writes ends with
    `> Measured on ...`: the processor's model, its logical processors, the
    operating system, and the Dart version and runtime. The model comes
    from the operating system on Linux, macOS and Windows, and is left out
    where it cannot be read. `showEnvironment: false` on
    `MarkdownTableRenderer` or `HtmlTableRenderer` leaves the line out;
    `TableRenderer.trailer` lets your own renderer write one.
  - `environmentSummary()` starts with the processor's model name and ends
    with the runtime, `JIT` or `AOT`.
- 🐛 **Fixes**
  - `--save` and `--baseline` naming the same file compared the run with
    itself, because `--save` wrote the file before `--baseline` read it.
    The baseline is now read first.

# 0.8.0

Tables always show how much faster or slower each row is, and progress
shows the cell count and the time left from the first process.

- 💥 **Breaking Changes**
  - Tables and the progress panel no longer mark a difference that is not
    significant: `(≈ same)` in text and 〰️ in Markdown and HTML are gone.
    Every row shows how many times faster or slower it is than the
    baseline, and nothing when the two are equal to two decimals (so the
    `🔺1x` of a ratio rounding to 1 is gone too).
    `ComparisonCell.isSimilar` still holds the test's result.
    `CellStyle.similarMark` and the `alpha` of `measureDiff` are
    deprecated and do nothing.
- ✨ **New**
  - Progress shows the number of cells (`cell 3/12`), its bar, the time
    left and the expected end from the first process on, and the time
    left as soon as the first benchmarks have warmed up. To count the
    cells, `runMain` first runs the program once without measuring: code
    outside the benchmarks runs twice, and its prints are dropped the
    first time. If the count cannot be made (the program throws, or calls
    `measure` or `measureAll` itself), the total shows when the first
    process ends, as before.

# 0.7.5

- 🐛 [**Fixes**]
  - The time left no longer grows while a slow cell is measured. It used
    the pace of the cells so far, which a cell of several minutes slowed
    for every cell left; it now follows how long each cell took in the
    first process, so it counts down through a slow cell too.
- ✨ [**Improvements**]
  - The progress panel has a rule above its header too, so it stands
    apart from the tables written above it.
  - A benchmark setting up shows a grey `○`, drawn the same size as the
    other icons, in place of `◌`; one paused part-way through its samples
    shows a cyan `○`.

# 0.7.4

- ✨ [**Improvements**]
  - The progress panel shows, for each benchmark, a bar of its samples,
    how much they vary (`±`, yellow above 2%), and how it compares with
    the cell's first benchmark so far (`1.41× faster`), with colors that
    set the numbers apart from their labels. It also says at what time
    the run should end.

# 0.7.3

- 🐛 [**Fixes**]
  - On a terminal, the progress display is drawn by a separate isolate,
    so its elapsed time keeps moving while one call of a synchronous
    benchmark takes many seconds; before, it stopped until the call
    returned. The tables written to the console go through that isolate
    too, so the two never overlap.
  - A benchmark that has finished setting up no longer shows `setting up`
    while the next one does.

# 0.7.2

- ✨ [**Improvements**]
  - A benchmark whose first run takes longer than warmup could last
    (`warmup` plus 2 s) counts that run as its warmup and keeps its first
    measured batch, instead of two more runs before its first sample. A
    competitor that took 40 s per call on a 1 MB input now costs 4 calls
    per process instead of 6 with `--full`. Faster benchmarks are measured
    as before.

# 0.7.1

- 🐛 [**Fixes**]
  - The progress display redraws as soon as a benchmark changes phase
    (setting up, warmed up, a new round, done), not only every 250 ms. A
    benchmark whose single run takes many seconds left it showing the
    previous cell, or nothing, until that run ended.

# 0.7.0

- 💥 [**Breaking Changes**]
  - `--thorough` -> `--full`, and `BenchmarkOptions.thorough` ->
    `BenchmarkOptions.full`: shorter to type. The old names are gone.
  - `--processes=N` splits each measurement between the N processes
    instead of repeating it in each: every process takes 1/N of the
    samples, rounds and time cap (at least 2 rounds), so pooling them
    takes about as long as one process. `--full` measures 40 samples
    in each of its 3 processes instead of 120, about 3 times sooner. On a
    codec library's UTF-8 rows, 18 runs showed no change in how much the
    results drift between runs; most of that drift comes from the process
    itself, which pooling still averages over.
- ✨ [**Improvements**]
  - Progress on standard error while benchmarks run: the cell being
    measured, what each of its benchmarks is doing (warming up, which
    round, samples so far and the time per run), and, from the second
    process of `--processes` on, how long is left. `--progress=MODE`
    picks how: `rich` (a panel redrawn in place), `line` (one line),
    `plain` (a line per cell, for logs), `off`, or `auto` (the default,
    which picks `plain` when standard error is not a terminal or `CI` is
    set). The tables and `--out` files are unchanged.
  - The other processes of `--processes` report their progress too; until
    now the first ones measured in silence.

# 0.6.0

Numbers closer to what a program pays, with their precision, following
the practice of JMH and BenchmarkDotNet. See `guides/how-it-works.md`.

- 💥 [**Breaking Changes**]
  - `Measurement.runtimeMicros` is the trimmed mean of the samples (all but
    the slowest 10%), not their 10th percentile. The 10th percentile
    measured code at its best and left out garbage collection that slows
    only some batches, which flattered code that allocates; the trimmed
    mean is close to what a program pays over many calls.
    `--statistic=p10` gives the old summary.
  - Batches take 50 ms, not 10 ms (25 ms with `--thorough`), so each one
    includes its share of garbage collection; on a codec library they
    drifted least between runs. A default run takes about 2 s per
    benchmark instead of 0.5 s. `--batch=MS` sets another length.
  - `--thorough` measures in 3 processes and pools their samples (see
    `--processes` below).
  - Cells measured in two or more processes show a 95% confidence margin
    after the value, such as `4 Gbps ±0.5%`; `CellStyle(margins: false)`
    and `TextTableRenderer(margins: false)` hide it. `Measurement.toString`
    shows the margin, when there is one, instead of the spread between
    batches.
  - `Measurement.sampleMicros` keeps the samples in the order measured,
    not sorted; `roundSizes` and `processRounds` say which round and
    process each came from.
- ✨ [**Improvements**]
  - New `Statistic` picks the summary: `trimmedMean` (the default), `p10`,
    `median`, `fencedMean`, `interquartileMean`, `hodgesLehmann` or
    `mean`, with `--statistic=`, `BenchmarkOptions.statistic` or
    `Measurement.fromSamples(statistic:)`. Saved results record it
    (`Measurement.statistic`), and a `--baseline` or `diff` against results
    summarized another way, including ones saved by earlier versions,
    summarizes their samples again first.
  - `Measurement.marginMicros` and `relativeMargin`: half the width of a
    95% confidence interval of the time, from a bootstrap of processes and
    their rounds, saved in JSON. One process cannot show how runs differ,
    so a single-process measurement has none.
  - `--processes=N` measures a program in N processes, one after another,
    and pools their samples into each cell (`Measurement.pooled`).
  - `dart run microbench pool` and `poolComparisons` pool runs saved
    separately with `--save`.
  - `--batch=MS` sets `BenchmarkOptions.batchTarget` from the command line.

# 0.5.1

- A noise cell shows only 〰️ (`&#12336;&#65039;` in HTML) instead of its
  ratio followed by 🔶.

# 0.5.0

One import, one command, and a rebuilt measurement engine.

- 💥 [**Breaking Changes**]
  - Requires Dart 3.0. Value types (`Measurement`, `BenchmarkOptions`,
    `Metric`, `Comparison` and its parts, `BenchmarkSettings`, `CellStyle`,
    `BenchmarkDiff`, `BenchmarkChange`, `SkippedBenchmark`) are `final`.
  - `package:microbench/microbench.dart` is the only import; `suite.dart`
    is merged into it (with `package:test`, hide one `group`).
  - `runSuite` -> `runMain`. `runRegistered` and `benchmarkColumns` are
    removed: declare a row over several inputs with
    `benchmark(..., column:)` in a loop.
  - Removed `embedFile`, `compileAndRun`, the `microbench:embed` and
    `microbench:exe` executables, and the exported command-line internals
    (`parseSettings`, `environmentSettings`, `runMainUsage`,
    `programOptionValues`, `settingsFromArgs`, the runner).
  - `BenchmarkOptions` is `warmup` (the minimum), `batchTarget` (10 ms),
    `samples` (40), `rounds` and `duration` (a cap for slow benchmarks);
    `minBatch`, `minSamples` and `batchSize` are removed.
  - `Measurement.runtimeMicros` is the 10th percentile of the samples, not
    the median. `Measurement.rounds` -> `Measurement.runs`, in JSON too.
  - `measureRate` and `measureDiff` show throughput when the benchmark has
    a `size`, else the rate; `metric` overrides it.
  - Arguments after `--` reach the program after a `--`, where `runMain`
    stops reading options.
- ⚙️ [**Engine**]
  - A comparison's benchmarks are verified before warmup, warm up in turns
    through one shared timing loop made megamorphic first, and record a
    fixed number of samples over alternating rounds.
  - On the JIT, identical benchmarks measured up to 23% apart and now agree
    within 1%. A default run takes 1.5-3 times less time. See
    `guides/how-it-works.md`.
- ✨ [**Improvements**]
  - Tables warn when a cell's batches vary by more than 10%, and `diff`
    warns when the two runs differ in runtime, Dart version or OS.
  - `BenchmarkSettings.formats` registers a `TableRenderer` for `--format`
    and `--out`.
  - `measureDiff` takes `alpha`; `ComparisonGroup` takes `baseline`.
  - `parseComparisons` throws a `FormatException` for JSON that is not
    tables, such as a file saved by 0.4.0, instead of a null-check error.
  - `compare`, `matrix` and `runComparison` in a plain `main()` read the
    runner's options.
  - Guides rewritten from beginner to advanced, with a new one on how the
    engine measures.
- 🐛 [**Fixes**]
  - The `js` target crashed with "self is not defined" on any program that
    uses a timer, including every suite.
  - An invalid `--filter` regular expression was ignored instead of exiting
    with usage.
  - Declarations after an `await` in a `runMain` body could run before the
    body finished.
  - Markdown and HTML cells always show their ratio to the baseline, with
    🔶 after it for noise. A ratio that rounded to `1x` showed 🌟 instead,
    and a noise cell showed only `≈`.

# 0.4.0

- Pass benchmark options directly to the runner, for example
  `dart run microbench --quick --filter=UTF8`. Use `--` to forward custom
  arguments to benchmark programs.
- When the runner finds no benchmarks, it shows a starter file and the
  command to run it.
- Filtered comparisons keep each group's original baseline, including when
  reloaded from a saved report. Filtering out the baseline hides its ratios.
- `microbench diff` distinguishes labels containing `/` and reports an
  error if two cells have the same title, group, row, and column.
- `parseComparisons` accepts indented JSON reports as well as compact JSON
  and JSON Lines.
- `measureAll` runs every open session's teardown, even if one throws, and
  preserves the first failure and its stack trace.
- If a benchmark process fails to start, the runner continues with the
  remaining programs and targets and exits with a failure status.

# 0.3.1

- A benchmark whose batches outlast the whole `duration` (runs of seconds)
  now sits out the remaining rounds, as before rounds existed, instead of
  running at least one batch in every round.

# 0.3.0

- **Breaking Changes**: `dart run microbench` with no command now runs the
  benchmarks under `benchmark/` instead of printing usage (exit code 64),
  and a first word that is not a command is taken as a path; `runMain`
  keeps settings from an enclosing `BenchmarkSettings.apply` that its
  arguments do not override.
- `runSuite(args, body)`: command-line options for benchmarks declared with
  `benchmark()` and `group()`.
- Benchmarks declared in a plain `void main()` read options from the
  `MICROBENCH_ARGS` environment variable, which `dart run microbench`
  now sets, so `dart run microbench <file> -- --quick` works without
  `runSuite`.
- `runMain` takes any setting its arguments leave out from an enclosing
  `BenchmarkSettings.apply`.
- Warmup no longer runs for tens of seconds when a run is shorter than a
  clock tick: it is timed on one running stopwatch instead of a sum of
  per-run readings that rounded to 0.
- `dart run microbench` runs benchmarks without the `run` command name,
  which stays as an alias.

# 0.2.0

- **Breaking Changes**: text tables mark noise with `(≈ same)` and end with
  warnings; Markdown and HTML cells may end with `≈`; `Measurement` JSON
  gains `sampleMicros`; comparisons measure their rows in alternating
  rounds, so timings shift slightly from 0.1.0.
- `compare` and `matrix`: comparison tables from maps of closures, sync or
  async.
- `package:microbench/suite.dart`: `benchmark()` and `group()`, declared
  like `package:test` and run automatically.
- `runMain(args, body)`: `--quick`, `--thorough`, `--filter`, `--format`,
  `--out`, `--verify`, `--save`, `--baseline` and `--threshold` for any
  benchmark program, through zone-scoped `BenchmarkSettings`.
- Rows of a column are measured in alternating rounds (A B B A);
  `BenchmarkOptions.rounds` and `BenchmarkOptions.thorough`. `measureAll`
  measures a list of benchmarks this way.
- Significance: `Measurement` keeps its samples (`sampleMicros`,
  `meanMicros`, `stdDevMicros`, `cv`); cells whose difference fails a
  Mann-Whitney U test (`mannWhitneyP`, `runComparison(alpha:)`) are marked
  `≈`, also in `measureDiff`.
- Warnings below tables for runs under 1 ns and times that do not grow with
  the input size (`Comparison.warnings`, `showWarnings:`).
- `verify:` on `compare`, `matrix`, `runComparison`, `measureAll` and
  `measureDiff` checks that rows return equal results (`deepEquals`),
  throwing `OutputMismatchError`.
- `JsonTableRenderer`, `Comparison.fromJson`, `parseComparisons`,
  `Metric.byName`, and `BenchmarkDiff` with `ChangeKind` for regression
  checks.
- Tables record their `environment` (`detectRuntime()`,
  `currentEnvironment()`).
- `dart run microbench run` compiles and runs benchmarks on `jit`, `aot`,
  `js` and `wasm` (`runBenchmarks`, `planRun`, `findBenchmarks`), and
  `dart run microbench diff` compares saved results.
- Guides: getting trustworthy numbers, and migrating from
  `benchmark_harness`.
- Bars no longer fail when a run is faster than the clock resolution, and
  infinite values format as `Infinity`.

# 0.1.0

- Initial release, extracted from the benchmark harness shared by
  [hashlib](https://pub.dev/packages/hashlib),
  [cipherlib](https://pub.dev/packages/cipherlib) and
  [convertlib](https://pub.dev/packages/convertlib).
- `SyncBenchmark`, `AsyncBenchmark` and `SkippedBenchmark`, with
  `SyncBenchmark.from` and `AsyncBenchmark.from` for closures.
- `BenchmarkOptions` for warmup, duration and batch sizing.
- `Measurement` with median, best, worst and median absolute deviation, and
  JSON support.
- `Metric.throughput`, `Metric.rate`, `Metric.runtime` and
  `Metric.perSecond`.
- `runComparison` and `Comparison`, rendered by `MarkdownTableRenderer`,
  `HtmlTableRenderer` and `TextTableRenderer`, or serialized with `toJson`.
- `package:microbench/io.dart`: `ReportFile`, `embedFile`, `compileAndRun`
  and `environmentSummary`.
- Executables `microbench:embed` and `microbench:exe`.
