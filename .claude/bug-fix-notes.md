# Bug fix: notes for microbench

Read with the shared `bug-fix` skill
(<https://github.com/bitanon/agent-skills/blob/main/plugins/dart/skills/bug-fix/SKILL.md>,
or `../agent-skills/plugins/dart/skills/bug-fix/SKILL.md`). These notes add only
what it cannot know, and win where the two disagree.

- **Regression tests** go in the test file of the feature that was wrong
  (the layout, references and fixed `Measurement`s:
  `.claude/testing-notes.md`).
- **A bug in the timing loop** (`lib/src/engine.dart`): also validate the
  fix with twin benchmarks on AOT and JIT, as `guides/how-it-works.md`
  describes.
