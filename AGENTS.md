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
  `src/benchmark.dart` (timing loop, sessions, `measureAll`),
  `src/options.dart`, `src/measurement.dart`, `src/metric.dart`,
  `src/comparison.dart` (`runComparison`), `src/renderer.dart`,
  `src/format.dart`, `src/stats.dart` (Mann-Whitney, `deepEquals`),
  `src/compare.dart` (`compare`, `matrix`), `src/settings.dart`
  (zone-scoped `BenchmarkSettings`), `src/main.dart` (`runMain`),
  `src/diff.dart`, `src/environment.dart`.
- `src/platform/`: `dart:io` access for the core goes through
  `platform_io.dart`, chosen by a conditional import over
  `platform_stub.dart` (the web). Keep both in step.
- `lib/suite.dart`: `benchmark()`/`group()` (`src/suite.dart`).
- `lib/io.dart`: VM-only helpers in `src/io/` (report files, the runner,
  the `microbench` command); re-exports the core.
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
  must keep: warmup, batch sizing from `BenchmarkOptions.batchSize`, the
  `_blackhole` store on every run, `_keepAlive()` after measuring, and
  teardown in `finally`. Sessions (`measureAll`) keep the alternating
  A B B A round order.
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
