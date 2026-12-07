# Bug fix: notes for microbench

Read with the shared `bug-fix` skill
(<https://github.com/bitanon/agent-skills/blob/main/skills/bug-fix/SKILL.md>,
or `../agent-skills/skills/bug-fix/SKILL.md`). These notes add only what it
cannot know, and win where the two disagree.

- **Regression tests** go in the matching `test/<area>_test.dart`. Anything
  that renders or ranks uses fixed `Measurement`s from `test/utils.dart`, so
  the expected output is exact.
- **The expected value** of a statistic comes from a textbook formula or an
  independent tool (Python's `statistics`, `scipy.stats`), cited in the
  test.
- **A bug in the timing loop** (`lib/src/engine.dart`): also validate the
  fix with twin benchmarks on AOT and JIT, as `guides/how-it-works.md`
  describes.
- **On node,** ints are doubles: no 64-bit literals or shifts past 31 bits,
  in tests too.
