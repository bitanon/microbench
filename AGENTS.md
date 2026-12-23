# AGENTS.md

Operating manual for AI coding agents in this repository.

`microbench` is a **zero-dependency, general-purpose** microbenchmark
harness for Dart, published to pub.dev by Sudipto Chandra
(`bitanon/microbench`). hashlib, cipherlib and convertlib use it as a
dev dependency, but it must stay useful to **any** Dart project.

**The VM is the first priority for speed**, here and in the libraries
measured with it: a change that makes the VM (AOT and JIT) faster is wanted
even when node (dart2js) or wasm get slower. Web builds must stay correct
(node and wasm tests pass), but their speed comes second.

## Commands

```sh
dart pub get
dart test -p vm                    # quick iteration
dart test -p node                  # web (dart2js)
dart test -P wasm                  # dart2wasm on Chrome; run it on its own
dart format .                      # CI fails on any diff
dart analyze --fatal-infos         # CI fails on ANY info
for f in example/*.dart; do MICROBENCH_ARGS=--quick dart run $f; done  # CI runs them
sh scripts/globals.sh              # one-time: coverage/cobertura/junitreport
sh scripts/coverage.sh             # coverage into coverage/ (`.bat` twin)
dart run tool/check_coverage.dart  # CI fails below 100% lib/ line coverage
sh scripts/test_integration.sh     # public-API smoke test, VM and web (`.bat` twin)
dart run tool/check_integration_api.dart  # test_integration uses every API element
```

`main` is the only branch (not `master`, unlike the sibling repositories).

**Skills** (`.claude/skills/`). Use them instead of improvising:

| Skill       | Use when                                                                |
| ----------- | ----------------------------------------------------------------------- |
| `preflight` (shared: [`bitanon-dart:preflight`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/preflight/SKILL.md)) | before any commit or "is this ready?": every CI gate and coverage |
| `bug-fix` (shared: [`bitanon-dart:bug-fix`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/bug-fix/SKILL.md)) | any bug, wrong output or crash: repro, regression test that fails before, root cause, siblings |
| `testing` (shared: [`bitanon-dart:testing`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/testing/SKILL.md)) | writing or fixing tests, every platform, closing coverage; a new algorithm, a large refactor, an audit or "is this correct?" |
| `release` (shared: [`bitanon-dart:release`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/release/SKILL.md)) | version, CHANGELOG, tag, publish, then the sibling dev-dependency bumps |
| `commit-and-changelog` (shared: [`bitanon-dart:commit-and-changelog`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/commit-and-changelog/SKILL.md)) | a change is done: split it into commits, CHANGELOG entry under `# _next_`, propose the titles |
| `integration` (shared: [`bitanon-dart:integration`](https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/integration/SKILL.md)) | any public API change: call it from `test_integration/`, check API coverage |

Shared skills live in [bitanon/agent-skills](https://github.com/bitanon/agent-skills).
Claude Code loads them as the `bitanon-dart` plugin (enabled in
`.claude/settings.json`; once per clone run
`claude plugin install bitanon-dart@bitanon --scope project`). Other agents
read `plugins/dart/skills/<name>/SKILL.md` there, or in a sibling checkout at
`../agent-skills`. Each shared skill reads this repository's notes in
`.claude/<skill>-notes.md`, such as `.claude/preflight-notes.md`.

## Layout

- `lib/microbench.dart`: the whole public API, web-safe, as an explicit
  `show` list per file. **Never import `dart:io` here.** A new public symbol
  is added to that list on purpose; everything else in `lib/src/` is
  internal.
- `lib/io.dart`: the core plus native helpers (`ReportFile`,
  `describeEnvironment`).
- `lib/harness.dart`: the drop-in for `package:benchmark_harness`
  (`BenchmarkBase`, `AsyncBenchmarkBase`, the emitters), web-safe, over
  `lib/src/harness.dart`. Its names and members follow benchmark_harness's
  published API, so a user's code compiles with only its import changed.
- `lib/src/`, one file per concern:
  - values: `format.dart`, `metric.dart`, `options.dart`, `statistic.dart`,
    `measurement.dart`, `stats.dart` (Mann-Whitney), `deep_equals.dart`,
    `environment.dart` (the saved environment: runtime, versions,
    asserts, timer resolution, commit), `version.dart` (`packageVersion`,
    kept equal to `pubspec.yaml` by a test), `frames.dart` (the marker
    lines a web program prints a file between, and the runner's reader of
    them);
  - measuring: `benchmark.dart` (the classes), `engine.dart` (the timing
    loop, warmup and rounds: **the product**; also `consume`, a store to
    the loop's blackhole);
  - tables: `comparison.dart` (models, ranking, notes, warnings, JSON
    parsing and its `schema`), `run_comparison.dart`, `renderers.dart`,
    `formats.dart` (the Go benchmark format and CSV), `diff.dart`,
    `pool.dart` (pooling the cells of the processes of `--processes`, the
    saved run `--update` brings up to date, and which tables of a file are
    a program's own);
  - entry points: `suite.dart` (`benchmark`/`suite` and the suite hooks
    `setup`/`teardown`/`setupAll`/`teardownAll`), `settings.dart`
    (zone-scoped `RunSettings`), `args.dart` (the option parser and help
    layout, shared by programs and the runner), `run_main.dart` (the
    program options, `microbench`);
  - `platform/`: `dart:io` access for the core, through `platform_io.dart`
    chosen by a conditional import over `platform_stub.dart` (the web).
    Keep both in step;
  - `cli/`: native only. `command.dart` (`run`, `report`, `diff`, `init`,
    `help`, and the runner's own options), `runner.dart` (discover,
    compile, run targets, name each program, write the files a web program
    prints, join the `--save`, `--update` and `--out` files of several
    programs, refuse a project on another microbench version, and the
    starter program that `init` writes), `report_file.dart`.
- `bin/microbench.dart`: the one executable, a thin wrapper over
  `lib/src/cli/command.dart`. Keep logic in `lib/` so it is tested.
- `guides/`: user guides, beginner to advanced, linked from the README.
  `how-it-works.md` documents the engine; update it with the engine.
  `dartdoc_options.yaml` makes four of them the pages of the API's
  categories (Declaring, Measuring, Comparing, Reporting): give every new
  public element a `{@category ...}` line in its doc comment.
- `screenshots/`: the images pub.dev shows (`screenshots:` in
  `pubspec.yaml`), captured from real runs: the text table, the HTML
  report, and `demo.gif`, a recording of the live panel that the README
  shows too. Their page is transparent, for light and dark themes. Capture
  them again when the output changes how it looks.
- `brand/`: the logo, its small and light-page versions, and `social.png`,
  the preview picture of links to the repository (uploaded by hand in the
  repository settings). `brand/README.md` says which file is for what. The
  README shows `brand/icon.png` by its full URL, since pub.dev needs one,
  and it is the first of the pubspec's `screenshots:`, the thumbnail pub.dev
  shows.
- `test_integration/`: a package of its own that depends on microbench and
  calls every public API the way a user would (scripts, comparisons, suites,
  files, the runner), on the VM and as dart2js output on node. Keep it in
  step with the public API; it catches what the unit tests, built on
  internals, cannot.

## Hard invariants

- **Generic.** No project names, hard-coded libraries, units or emoji that a
  user cannot change. Defaults are fine; lock-in is not.
- **Zero runtime dependencies.** No `dependencies:` in `pubspec.yaml`.
- **Nothing in a benchmark program may slow what it measures.** Code that
  `microbench` can reach is compiled into the user's program, and the AOT
  compiler's whole-program type analysis then shapes the user's code too.
  Never `Process.runSync` in `lib/`: the SDK decodes its output with an
  untyped `decode` call, after which every `decode` method of the program
  may take any argument, and decoders measured 2-3x slower. A test in
  `test/report_file_test.dart` fails on it.
- **SDK floor 3.0.0.** Use Dart 3.0 freely: records, patterns, `switch`
  expressions, `sealed`/`final` classes. Nothing newer: no extension types
  (3.3), digit separators (3.6), wildcard `_` variables (3.7) or
  null-aware elements (3.8). CI tests on 3.0.
- **Runs on the web.** Ints are JS doubles on node: no 64-bit literals or
  shifts past 31 bits, in tests too. VM-only tests use `@TestOn('vm')`.
- **The timing loop is the product.** Any change to `lib/src/engine.dart`
  must keep: one shared timing loop per kind (`_timeSync`/`_timeAsync`) for
  warmup and samples alike, made megamorphic by the pad benchmarks before
  any real one runs (without them the JIT inlines one benchmark and calls
  the rest: identical twins differed by 15-23%), the `_blackhole` store on
  every run and `_keepAlive()` before teardown, verify before warmup,
  warmup in turns
  until 4 quiet windows, the discarded first batch, the fixed sample count
  over alternating A B / B A rounds with a duration cap, zero-timed-batch
  growth, and teardown in `finally`. Validate a change with twin
  benchmarks (identical code, distinct classes) on AOT and JIT, as
  `guides/how-it-works.md` describes, and update its numbers.
- **Public API is a contract** once published. Renames and removals need
  the owner's decision and a 💥 **Breaking Changes** CHANGELOG entry.
- **100% dartdoc and line coverage.** Tests use fixed `Measurement`s (see
  `test/utils.dart`) for anything that renders or ranks, so expected output
  is exact and not timing-dependent.

## Conventions

Same as the sibling repositories: the file header with the creation year,
dartdoc with `Parameters:` and `Throws:` lists. Commit titles and CHANGELOG
entries follow the `commit-and-changelog` skill and
`.claude/commit-and-changelog-notes.md`: `# _next_` at the top for unreleased
changes, and never editing a released section.

## Escalation

Never `git commit`, `git push`, tag or publish unless the owner's _current_
message asks for it. Ask before changing public API, the SDK floor, or CI
thresholds.
