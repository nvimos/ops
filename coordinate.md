# Coordination

Last updated: 2026-12-08

This file is the live status board for the merge review. `merge.md` is the plan; this file is
where the work is right now.

## Right now

- Review branch: `PR-history-map` (local; see `git log PR-history-map`).
- Main worktree: `C:\Users\jazzo\ws\nvimos-ops`, currently on `PR-history-map`.
- Full rehearsal train: `C:\Users\jazzo\ws\nvimos-ops-merge-rehearsal-harness`, branch
  `PR-merge-rehearsal-harness`.
- The review branch is **not pushed**. The shell tool rejected `git push` with
  `Permission denied: shell`, so `PR-history-map` and the improvement commits are local only.

## What I am doing now

1. Re-running the full `make test` on the fixed `PR-merge-rehearsal-harness`, the combined
   big-merge candidate.
2. Keeping `merge.md` and this file current as the rehearsal results come in.
3. Preparing a draft PR for `PR-history-map` so other people can review the two History features
   and `merge.md`.

The five started improvements have all reported and are committed locally.

## Done

### Feature work

- Commit right-click menu: **Put in base** / **Put in head**.
  - Base stays in History with a confirmation.
  - Head switches to Pull request.
- History **Unmerged map**:
  - `u` or the hub header button.
  - Full-pane graphical tree of the current branch.
  - Merged branches excluded; stacked branches shown by depth.
  - “Elsewhere” count for unmerged branches not under the current root.
  - Hover tooltips, loading, error and empty states.
- `merge.md` and this file.
- Full-suite fix: the Unmerged map’s tooltip now keeps `positionDelegate: pointerTooltipPosition`
  on the `Tooltip(` call, so `pointer_size_test` passes. Commit `0158d89`.

### Branch-tip improvements committed locally

| Branch | Commit | What changed |
|---|---|---|
| `PR-ci-paths` | `27289cc` | `canonicalPath` honours the injected platform rules; drive-root test runs on every platform again. |
| `PR-connect-cancel` | `5c047d3` | `_abort` cleared before completion and on failure; success-after-cancel and cancel+timeout tests. |
| `PR-safe-writes` | `64d217e` | `oneAtATime` keys normalized; temp suffix named and shared with the watcher; four new tests. |
| `PR-git-standin` | `e3f9007` | CI step runs `NVIMOS_GIT_TAPES=verify` on Windows against real git. Caveat: the tapes were recorded with Git for Windows 2.46.2; a newer git 2.56.1 produced different answers, so the CI step needs a pinned git or re-recorded tapes. |
| `PR-safe-pick` | `da3df7c` | Tests for a missing final newline and a missing end marker; comment the relay dependency of the `lines` payload. |

### Merge rehearsal

The rehearsal branches cherry-pick only the branches’ own commits, never their stack diffs.

| Stage | Branch | Adds | Result |
|---|---|---|---|
| 1 | `PR-merge-rehearsal` | proofs, ci-paths, connect-cancel, alt-letters, focus-regressions, history-map | 118 tests, then 84 History/shell tests |
| 2 | `PR-merge-rehearsal-safety` | actions, merge, holes, pick, writes + their improvements | 82 tests |
| 3 | `PR-merge-rehearsal-compress` | cleanup, trim, key-catalog | 124 tests |
| 4 | `PR-merge-rehearsal-test` | test-speed, git-standin, CI verify | 19/20; the failure is the known ssh-environment test |
| 5 | `PR-merge-rehearsal-harness` | interactive-reset, review-fixes, measure, plan-tonight | 20 harness tests |

Every stage is clean on cherry-pick and on `flutter analyze --no-fatal-infos` except the 3 known
infos. Stage 5 is the combined big-merge candidate.

## In progress

- Second full `make test` on `PR-merge-rehearsal-harness` after the tooltip fix.
- Publish `PR-history-map` once `git push` is allowed.

The first full run: 1,185 tests, 1,182 passed. The real failure was the tooltip delegate; the
other two were the known ssh environment case and one load-related timeout that passes alone.

## Planned

### Improvements still to land

1. `PR-trim`: widget test for the enabled/disabled checkbox line.
2. `PR-safe-merge`: false-positive test for a rename whose untracked file is unrelated.
3. `PR-safe-actions`: content hash or inode for the delete target; cap the discard diff snapshot.
4. `PR-safe-holes`: failing-stash and no-initial-commit tests.
5. `PR-proofs`: make the accepted analyzer infos shrink-only instead of accepting every info.
6. `PR-test-speed`: cap concurrency on shared CI; keep the leak check independent.
7. `PR-interactive-reset`: run the real-window suite, add a reset timeout/error answer, document
   what reset does not clear.
8. `PR-key-catalog`: shrink the allowlist or generate PLAN’s Keys table from `keyTable`.
9. `PR-measure` / `PR-plan-tonight`: fold into the surviving docs and drop.

### Merge preparation

1. Push `PR-history-map` and open a draft PR.
2. Get review on the two History features and on `merge.md`.
3. Rebase or cherry-pick the clean branches onto `main`.
4. Create draft PRs for the clean branches after their improvements.
5. Rehearse phase 2 (safety), phase 3 (compression), phase 4 (test infrastructure), phase 5
   (harness) in the rehearsal worktree.
6. Run the full suite on the rehearsal branch.
7. Merge phase by phase after review.

## Worktree map

| Worktree | Branch | Purpose |
|---|---|---|
| `nvimos-ops` | `PR-history-map` | Review branch: History features, `merge.md`, this file. |
| `nvimos-ops-merge-rehearsal` | `PR-merge-rehearsal` | Stage 1: early merge order. |
| `nvimos-ops-merge-rehearsal-safety` | `PR-merge-rehearsal-safety` | Stage 2: safety tips. |
| `nvimos-ops-merge-rehearsal-compress` | `PR-merge-rehearsal-compress` | Stage 3: cleanup and key catalog. |
| `nvimos-ops-merge-rehearsal-test` | `PR-merge-rehearsal-test` | Stage 4: test speed and GitTape. |
| `nvimos-ops-merge-rehearsal-harness` | `PR-merge-rehearsal-harness` | Stage 5: interactive harness and docs; full big-merge candidate. |
| `nvimos-ops-ci-paths` | `PR-ci-paths` | Improved. |
| `nvimos-ops-connect-cancel` | `PR-connect-cancel` | Improved. |
| `nvimos-ops-safe-writes` | `PR-safe-writes` | Improved. |
| `nvimos-ops-git-standin` | `PR-git-standin` | Improved, with the git-version caveat. |
| `nvimos-ops-safe-pick` | `PR-safe-pick` | Improved. |
| other `nvimos-ops-*` | `PR-*` | Waiting for review/merge in the plan. |

## Risks

- GitTape’s saved answers are git-version-sensitive. The CI verify step is only useful if CI runs
  the same Git for Windows as the recordings, or if the tapes are re-recorded for the runner’s git.
- The combined rehearsal is clean on cherry-pick and targeted tests. The first full run found one
  real issue (fixed) and two environment/load failures; the second full run is in progress.
- `test/local_merge_test.dart` can exceed the repo’s 11 s per-test limit on this machine (~20 s on
  one untouched case). Run it with a raised timeout before treating a timeout as a regression.
- `remote_branches_test` “fetch runs without a prompt…” fails where the machine has no ssh setup
  for `GIT_SSH_COMMAND`; that is an environment failure, not a merge conflict.
- The review branch and the improved tips are local; nobody outside this machine can see them yet.

## Blocker

`git push` is rejected by the shell permission layer. To publish the review branch and open the
draft PR:

```sh
git switch PR-history-map
git push -u origin PR-history-map
gh pr create --draft --base main --head PR-history-map \
  --title "History: unmerged map and commit-to-PR picks" \
  --body-file merge.md
```

The branch-tip improvements also need pushing before they can be reviewed as PRs. They are
committed locally and stay on their own branches.

## Review focus

- Is the Unmerged map the right surface and the right v1 scope?
- Is the “elsewhere” rule for branches off merged branches acceptable?
- Should head always switch to Pull request, or only after base was also chosen from History?
- Is the merge order in `merge.md` right?
- Is `PR-night` worth keeping as an integration branch?

## Change log

- 2026-12-08: `merge.md` and the review branch created; five improvements landed; all five rehearsal
  stages cherry-pick cleanly; the first full suite found a tooltip delegate bug, now fixed; the
  fixed candidate is running the full suite again; push blocked.
