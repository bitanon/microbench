---
name: preflight
description: Run every microbench CI gate locally (format, analyze, vm/node/wasm, example, coverage, publish dry run) and report one table. Use before committing, "is this ready?", "run the checks", or a release.
---

# Preflight: mirror CI locally

Run from the repo root. **Run every gate that applies, even after a failure**,
so the report shows everything at once; then fix and re-run until green.

| # | Gate | Command | When |
|---|---|---|---|
| 0 | deps | `dart pub get` | `pubspec.yaml` changed, or first run |
| 1 | format | `dart format --output=none --set-exit-if-changed .` | always |
| 2 | analyze | `dart analyze --fatal-infos` | always |
| 3 | vm | `dart test -p vm` | always |
| 4 | node | `dart test -p node` | always (CI runs it on every push) |
| 5 | wasm | `dart test -P wasm` | always if Chrome is installed; else SKIPPED with reason |
| 6 | examples | `for f in example/*.dart; do MICROBENCH_ARGS=--quick dart run "$f" \|\| break; done` (every one must exit 0) | always |
| 7 | coverage | `dart pub global run coverage:test_with_coverage --platform vm -- -P coverage`, then `dart run tool/check_coverage.dart` | `lib/` changed |
| 8 | integration | `sh scripts/test_integration.sh` (VM and dart2js on node; SKIPPED web half with reason if node is missing) | `test_integration/` or `lib/`'s public API changed |
| 8b | executables | `dart run bin/microbench.dart help`, `dart run bin/embed.dart --help` and `dart run bin/exe.dart --help` | `bin/` or `lib/src/io/` changed |
| 9 | publish | `dart pub publish --dry-run` | releases |

- Run gate 5 as its **own command**, never chained after others: chained, it
  has hung.
- **pana is not a local gate.** CI's release matrix runs
  `pana --exit-code-threshold 0`; don't install or run it here.
- First coverage run on a machine: `dart pub global activate coverage` once.

## On failure

- **format:** run `dart format .` and check the diff.
- **vm passes, node or wasm fails:** suspect JS int semantics (53-bit ints,
  32-bit shifts), in the test as well as in `lib/`. `1 << 31` and up, or a
  large `pow` of ints, differ on node. Tests that need `dart:io` use
  `@TestOn('vm')`.
- **A rendering test fails:** expected tables are exact. Compare line by line;
  never loosen an exact `expect` to `contains` to make it pass.
- **A timing test is flaky:** use the fixed `Measurement`s and
  `FixedBenchmark` from `test/utils.dart` instead of real timing for anything
  that ranks or renders. Only the timing-loop tests measure for real, and they
  assert counts and lower bounds, never speeds.
- **coverage:** `lib/` must stay at **100%** line coverage (CI enforces it).
  `tool/check_coverage.dart` lists every uncovered line; add tests until it
  exits 0.
- **A tool is missing** (Node.js, Chrome, a global package): report the gate as
  SKIPPED with the reason and how to install it; never report it as passed.

## Report

One table: gate, PASS / FAIL / SKIPPED (with reason), and a one-line detail on
failures. If you fixed anything, say what and show the final green run. Never
report "tests pass" from a `-p vm`-only run. Preflight never commits, tags or
pushes.
