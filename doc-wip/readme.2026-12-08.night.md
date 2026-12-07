# Night of 2026-12-07: where things stand (written 00:50)

## Ops

- `main` is untouched. Tonight's work is on `PR-night`.
- CI was green on Windows, macOS and Linux up to the `PLAN.md` update; the five file-writing fixes
  were pushed after that and were still running.
- Still being built, not on `PR-night` yet:
  - `PR-safe-holes`: stash message after a failed rollback, discard before a failing merge, binary
    file saved while the dialog is open, ignored file overwritten by a clean merge
  - `PR-safe-pick`: conflict side pick and CRLF/BOM, diff3 base text, discarding unseen hunk lines

## What was fixed (each in `PR-night`)

- discard and delete act only on what was asked about; `[ ]` in a file name is not a pattern
- a merge over an untracked file refuses; the branch is put back if the folder cannot follow
- Alt+letter no longer runs commands (Alt+X deleted in Add and Ignore)
- Escape closes History's branch dialog; Ctrl/Alt on Directories
- settings saves, archive spec text, CRLF/BOM, overlapping planning edits, Dirname's stale rule
- Cancel ends a connect; interactive soft reset; test and CI fixes

## Relay (local only, nothing pushed)

- `PR-literal-paths` then `PR-safe-merge`: file names and the half-done merge
- being built: `PR-safe-holes`, `PR-safe-writes`

## Try by hand

- `make test-interactive`: the reset has never met the real window
- AltGr brackets and braces still type; Ctrl+R on Directories does nothing

## Yours to decide

- Merge again after a restart throws away resolved conflicts: ask, keep or reuse?
- Ignore-and-untrack drops a partly staged version without asking
- "Checkout and discard" overwrites untracked files the dialog does not list
- `make verify-maintain` now passes any analyzer info, not only the three accepted ones
- Build the key catalog (Help from one list, checked against `PLAN.md`)?
- Push `nvimos-meta` (local commits) and the relay branches?
- Merge `PR-night` into `main`
