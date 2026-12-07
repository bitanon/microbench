# Testing: notes for microbench

Read with the shared `testing` skill
(<https://github.com/bitanon/agent-skills/blob/main/skills/testing/SKILL.md>,
or `../agent-skills/skills/testing/SKILL.md`). These notes add only what it
cannot know, and win where the two disagree.

- **References:** a statistic's textbook formula, or an independent tool
  (Python's `statistics`, `scipy.stats`), with the command or values in a
  comment.
- **Exact output:** anything that renders or ranks is tested with fixed
  `Measurement`s from `test/utils.dart`, never with timed runs.
- **The timing loop** (`lib/src/engine.dart`) is proven by twin
  benchmarks on AOT and JIT, as `guides/how-it-works.md` describes; its
  invariants are listed in `AGENTS.md`.
- **Coverage:** CI enforces 100%. The existing `coverage:ignore` blocks
  (a real terminal, child processes, web-only branches, `_keepAlive`) are
  approved.
