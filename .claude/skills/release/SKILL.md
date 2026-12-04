---
name: release
description: Release microbench: version, CHANGELOG, Version X.Y.Z commit, tag, CI watch, pub.dev check, then the dev-dependency bumps in hashlib, cipherlib and convertlib. Use when asked to release, publish, ship, cut a version, or tag.
argument-hint: "[X.Y.Z | patch | minor | major]"
---

# Release: tag-driven publish to pub.dev

Pushing tag `vX.Y.Z` runs `.github/workflows/release.yml`:

1. checks that the tag equals `pubspec.yaml`'s version;
2. runs `test.yml` with `release: true` (adds the beta SDK and
   `pana --exit-code-threshold 0` to the usual matrix);
3. publishes to pub.dev via OIDC;
4. creates a GitHub release whose notes are the **top CHANGELOG section**.

Your job: make tag, pubspec and CHANGELOG agree, and push nothing CI will
reject.

**First release only:** pub.dev publishes from GitHub Actions only for a
package that already exists with automated publishing turned on (package
admin page: repository `bitanon/microbench`, tag pattern `v{{version}}`).
Until the owner has published once by hand and turned that on, step 3 fails.
Check first:

```sh
curl -s -o /dev/null -w "%{http_code}\n" https://pub.dev/api/packages/microbench
```

A 404 means the owner has to publish manually; stop and say so.

## Hard rules

- **The owner picks the version.** Propose one with a reason and wait.
- **Tag, `version:` and the top `# X.Y.Z` heading are identical, on one
  commit.**
- **Never move, reuse or delete a tag.** A botched release gets a new patch
  version.
- **Never run `dart pub publish`** (only `--dry-run`); CI publishes.
- **Commit, push and tag only on the owner's go-ahead in the current
  message.** Ask once, covering commit + push + tag together.
- Release only from a clean `main` that is in sync with `origin/main`.

## Steps

1. **Preflight** (`preflight` skill, including the publish dry-run gate).
   Everything green.
2. **Propose the version.** Read what changed since the last tag:
   ```sh
   last=$(git describe --tags --abbrev=0)
   git log --oneline $last..HEAD
   git diff --stat $last..HEAD -- lib/ bin/
   ```
   Before 1.0.0, a breaking change bumps the minor version and anything else
   the patch version. From 1.0.0:
   - **major:** a removed or renamed public symbol or executable option, a
     changed output format that users may parse (JSON keys, text layout), or
     an SDK floor change;
   - **minor:** a new class, method, parameter, metric, renderer or option;
   - **patch:** a fix, docs, or internal change.
3. **CHANGELOG:** rename `# _next_` to `# X.Y.Z`. If there is no `# _next_`,
   write the section from the log above. House style: `-` bullets, backticked
   identifiers, `**Breaking Changes**:` first, renames as `` `old` -> `new` ``.
   Readers see it verbatim as the release notes.
4. **`pubspec.yaml`:** `version: X.Y.Z`.
5. **Verify and commit:**
   ```sh
   grep '^version:' pubspec.yaml; head -1 CHANGELOG.md   # both say X.Y.Z
   git add CHANGELOG.md pubspec.yaml
   git commit -m "Version X.Y.Z"
   ```
6. **Push and wait for green** before tagging, so a CI failure costs a fix
   commit instead of a burned version:
   ```sh
   git push origin main
   gh run watch "$(gh run list --workflow=test.yml --branch main --limit 1 --json databaseId -q '.[0].databaseId')" --exit-status
   ```
7. **Tag and watch the release:**
   ```sh
   git tag vX.Y.Z && git push origin vX.Y.Z
   gh run watch "$(gh run list --workflow=release.yml --limit 1 --json databaseId -q '.[0].databaseId')" --exit-status
   ```
   - Fails **before** publish → fix on `main` and release a new patch
     version. Don't re-tag.
   - Fails **after** publish → the release is live; fix the leftover (e.g. the
     GitHub release) and say so.
8. **Verify pub.dev** (can take a few minutes):
   ```sh
   curl -s https://pub.dev/api/packages/microbench | python -c "import json,sys; print(json.load(sys.stdin)['latest']['version'])"
   ```
9. **Bump the dev dependency where needed.** hashlib, cipherlib and
   convertlib (usually `../hashlib` etc.; locate them, don't assume) use
   microbench under `dev_dependencies`. Bump their constraint only if the
   release is breaking for them or they need a new feature:
   - set `microbench: ^X.Y.Z`, run `dart pub get`, run that repo's
     benchmark entry point once with quick options or its `preflight`;
   - a dev-dependency change needs no CHANGELOG entry and no release there;
   - commit (`Bump \`microbench\` to \`^X.Y.Z\``) only with the owner's
     go-ahead.

## Report

Released version, both workflow run URLs and statuses, the pub.dev latest
version, and the state of each sibling bump (done, uncommitted, not needed).
