# Integration: notes for microbench

Read with the shared `integration` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/integration/SKILL.md>,
or `../agent-skills/plugins/dart/skills/integration/SKILL.md`). These notes win
where the two disagree.

Values that depend on timing are checked for sign and shape; everything
else is checked exactly (`check` deep-compares lists and maps).

## Layout

```
main.dart             runs the sections, throws on failure
src/common.dart       opts (short MeasureOptions), isVm, and the helpers:
                      show, check, checkThat, section, finish
src/api.dart          pure values: formats, metrics, measurements and
                      statistics, options, value helpers, CellStyle
src/benchmarks.dart   the benchmark classes, verify, skipping
src/comparison.dart   compareTable, the renderers, the JSON
                      round trip, BenchmarkDiff
src/settings.dart     settings and their command-line form
src/suite.dart        declared suites, their hooks, consume
src/web.dart          what runs the same on the web
src/extending.dart    a user Renderer, and the renderers' parts
src/runner.dart       VM only: microbench scripts, --out / --save / --baseline
                      files, ReportFile, `dart run microbench` processes
                      (report, diff --format, the js target's files)
```

A green run ends with "All checks passed." for each runtime; a failed one
throws, listing the failed checks.

## Verify

```sh
sh scripts/test_integration.sh            # VM, then dart2js on node (`.bat` twin)
dart run tool/check_integration_api.dart  # must name every API element
```

The script compiles the app with dart2js and runs it on node with a
one-line `self` shim. Without node, the web half is SKIPPED; say so.

## Where new API goes

- **A pure value or helper:** `api.dart`.
- **A benchmark class or option of measuring:** `benchmarks.dart`.
- **A table, renderer or diff feature:** `comparison.dart`; a new renderer
  hook also in `extending.dart`.
- **Anything that touches files or processes:** `runner.dart`, which runs
  only when `isVm`.

## Traps

- Keep `opts` short: the whole run, both runtimes, takes seconds.
- Timing-dependent results (verdicts, p-values, which row is best) are
  shown with `show`, never compared exactly.
- The runner writes into `test_integration/build/integration/`; child
  processes run programs written there.
