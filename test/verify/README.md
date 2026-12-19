# test/verify: tests that prove a task's Verify boxes

Run `make test-verify` (between releases, or to check that a feature still works). `make test`
and the CI test job leave this folder out (`--exclude-tags=verify`). Real-window checks are the
other half: `make test-interactive case=verify-*`.

- One file per source task: `verify_task_<n>_test.dart`; `make test-verify task=<n>` runs one.
- Every file starts with `@Tags(['verify'])` and `library;`; `test/verify_dir_tags_test.dart`
  (part of `make test`) fails when a file here lacks the tag.
- A one-off adds `'oneoff'` and a first line `// retire: after <yyyy-mm-dd>, <reason>`.
  `make test-verify oneoff=0` leaves one-offs out. A retired one-off moves to
  `test/verify/archive/` for 3 months, then is deleted (the verify-check rule in CLAUDE.md).
- A test that guards a rule CLAUDE.md states stays as a regression check (tag `verify` only).
