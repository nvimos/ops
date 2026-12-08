# Night of 2026-12-07: where things stand (updated 03:21 on 2026-12-08)

## Ops

- `main` is untouched. Tonight's work is all on `PR-night`.
- CI on `ffabbec` (run 47969607568) was still running at 03:21: check it with
  `gh run list --branch PR-night --limit 1`. The run before the last merges was green on Windows,
  macOS and Linux; the next failed only on Linux, in one new test that `ffabbec` fixes.
- This note's last update is committed but not pushed.

## What was fixed

- discard and delete act only on what was asked about, binary files too; `[ ]` in a file name is not
  a pattern
- merge: refuses over untracked, case-only and ignored files; puts the branch back; names the stash
  when it cannot give edits back; discard keeps them stashed until the merge went through
- conflict side pick keeps CRLF and BOM and drops the diff3 base
- Alt+letter no longer runs commands (Alt+X deleted in Add and Ignore)
- Escape closes History's branch dialog; Ctrl/Alt on Directories
- settings saves, archive spec text, CRLF/BOM, overlapping planning edits, Dirname's stale rule
- Cancel ends a connect; interactive soft reset; test and CI fixes

## Relay (local only, nothing pushed)

- everything is on its local `PR-night` (`../nvimos-relay-night`); the whole suite passed on
  Windows, Linux has not seen it
- Ops `PR-night` sends the shown lines with a hunk discard: not tried end to end against this relay

## Try by hand

- `make test-interactive`: the reset has never met the real window
- AltGr brackets and braces still type; Ctrl+R on Directories does nothing
- discard, delete and a merge on a throwaway repository

## Not covered

- ignore files are still written in place on Windows (replacing them drops Hidden)
- "stash" with a staged deletion of a merged file is refused with Git's own error (older)

## Yours to decide

- Merge again after a restart throws away resolved conflicts: ask, keep or reuse?
- Ignore-and-untrack drops a partly staged version without asking
- "Checkout and discard" overwrites untracked files the dialog does not list
- `make verify-maintain` now passes any analyzer info, not only the three accepted ones
- Build the key catalog (Help from one list, checked against `PLAN.md`)?
- Push `nvimos-meta` and the relay branches?
- Merge `PR-night` into `main`
