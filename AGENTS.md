# AGENTS.md

Operating manual for AI coding agents in this repository.

`microbench` is a **zero-dependency, general-purpose** microbenchmark
harness for Dart, published to pub.dev by Sudipto Chandra
(`bitanon/microbench`). hashlib, cipherlib and convertlib use it as a
dev dependency, but it must stay useful to **any** Dart project.

## Commands

```sh
dart pub get
dart test -p vm                    # quick iteration
dart test -p node                  # web (dart2js)
dart test -P wasm                  # dart2wasm on Chrome; run it on its own
dart format .                      # CI fails on any diff
dart analyze --fatal-infos         # CI fails on ANY info
for f in example/*.dart; do MICROBENCH_ARGS=--quick dart run $f; done  # CI runs them
dart pub global run coverage:test_with_coverage --platform vm -- -P coverage
dart run tool/check_coverage.dart  # CI fails below 100% lib/ line coverage
sh scripts/test_integration.sh     # public-API smoke test, VM and web (`.bat` twin)
```

`main` is the only branch (not `master`, unlike the sibling repositories).

**Skills** (`.claude/skills/`). Use them instead of improvising:

| Skill | Use when |
|---|---|
| `preflight` | before any commit or "is this ready?": every CI gate and coverage |
| `release` | version, CHANGELOG, tag, publish, then the sibling dev-dependency bumps |

## Layout

- `lib/microbench.dart`: web-safe core. **Never import `dart:io` here.**
- `lib/src/core/`: pure values and helpers, no benchmarking.
  `format.dart` (`formatSize`/`formatDuration`/`ratioText`, …),
  `measurement.dart`, `metric.dart`, `options.dart`,
  `stats.dart` (Mann-Whitney), `deep_equals.dart`, `environment.dart`.
- `lib/src/bench/`: measuring. `bench.dart` is the library; its parts are
  `benchmark.dart` (the classes), `sync_benchmark.dart`,
  `async_benchmark.dart`, `closure_benchmark.dart`, `session.dart` (the
  timing loop) and `measure_all.dart` (alternating rounds).
- `lib/src/table/`: tables. `table.dart` is the library; its parts are
  `comparison.dart` (the models), `cell.dart` (ranking), `json.dart`
  (`parseComparisons`) and `run.dart` (`runComparison`).
- `lib/src/renderer/`: rendering. `renderer.dart` is the library; its parts
  are `base.dart` (the interface, escapes), `cell_style.dart`,
  `markdown.dart`, `html.dart`, `text.dart`, `json.dart`.
- `lib/src/diff/`: `diff.dart` library; `benchmark_diff.dart`,
  `change.dart`.
- `lib/src/compare.dart`: `compare` and `matrix`.
- `lib/src/settings.dart`: zone-scoped `BenchmarkSettings`.
- `lib/src/main/`: the command line. `main.dart` is the library; its parts
  are `args.dart` (`effectiveArgs`), `parse_settings.dart`,
  `run_main.dart` (`runMain`), `program_options.dart`.
- `lib/src/suite/`: `benchmark()`/`group()` (`suite.dart` library;
  `declare.dart`, `registered.dart`).
- `lib/src/platform/`: `dart:io` access for the core goes through
  `platform_io.dart`, chosen by a conditional import over
  `platform_stub.dart` (the web). Keep both in step.
- `lib/src/io/`: VM-only helpers (`dart:io`). `command.dart` (the
  `microbench` command; parts in `command/`: `usage.dart`,
  `run_command.dart`, `diff_command.dart`), `runner/` (`runner.dart`
  library; `plan.dart`, `discover.dart`, `execute.dart`),
  `report_file.dart`, `embed.dart`, `compile.dart`,
  `first_benchmark_hint.dart`.
- `lib/suite.dart`: re-exports the core plus `src/suite/`.
- `lib/io.dart`: re-exports the core plus `src/io/`.
- `bin/`: thin CLIs over `lib/src/io/` (`microbench`, `embed`, `exe`). Keep
  logic in `lib/` so it is tested and covered.
- `guides/`: user guides linked from the README.
- `test_integration/`: a package of its own that depends on microbench and
  calls every public API the way a user would (scripts, comparisons, suites,
  files, the runner), on the VM and as dart2js output on node. Keep it in
  step with the public API; it catches what the unit tests, built on
  internals, cannot.

## Hard invariants

- **Generic.** No project names, hard-coded libraries, units or emoji that a
  user cannot change. Defaults are fine; lock-in is not.
- **Zero runtime dependencies.** No `dependencies:` in `pubspec.yaml`.
- **SDK floor 2.19.0.** No records, patterns, class modifiers, `switch`
  expressions or inline classes. CI tests on 2.19.
- **Runs on the web.** Ints are JS doubles on node: no 64-bit literals or
  shifts past 31 bits, in tests too. VM-only tests use `@TestOn('vm')`.
- **The timing loop is the product.** Any change to `measureSync`/`measure`
  must keep: warmup (which ends early once the per-call time stops
  improving), batch sizing from `BenchmarkOptions.batchSize`, the
  `_blackhole` store on every run, `_keepAlive()` after measuring, the
  early stop once the low end settles for `BenchmarkOptions.minSamples`
  batches, the zero-timed-batch growth via `growBatch`, and teardown in
  `finally`. Sessions (`measureAll`) keep the alternating A B B A round
  order.
- **Public API is a contract** once published. Renames and removals need
  the owner's decision and a `**Breaking Changes**:` CHANGELOG entry.
- **100% dartdoc and line coverage.** Tests use fixed `Measurement`s (see
  `test/utils.dart`) for anything that renders or ranks, so expected output
  is exact and not timing-dependent.

## Conventions

Same as the sibling repositories: the file header with the creation year,
dartdoc with `Parameters:` and `Throws:` lists, imperative capitalized commit
titles with identifiers in backticks, `# _next_` at the top of CHANGELOG for
unreleased changes, and never editing a released section.

## Escalation

Never `git commit`, `git push`, tag or publish unless the owner's *current*
message asks for it. Ask before changing public API, the SDK floor, or CI
thresholds.
