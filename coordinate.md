# Coordination

Last updated: 2026-12-08

This file is the live status board for the merge review. `merge.md` is the plan; this file is
where the work is right now.

## Right now

- Review branch: `PR-history-map` (local, commit `640b81a`, then the docs commit on top).
- Main worktree: `C:\Users\jazzo\ws\nvimos-ops`, currently on `PR-history-map`.
- Merge rehearsal: `C:\Users\jazzo\ws\nvimos-ops-merge-rehearsal`, branch
  `PR-merge-rehearsal`.
- The review branch is **not pushed**. The shell tool rejected `git push` with
  `Permission denied: shell`, so `PR-history-map` and the improvement commits are local only.

## What I am doing now

1. Rehearsing phase 2 (safety) with only the relevant tip commits cherry-picked onto the rehearsal
   branch.
2. Keeping the merge rehearsal green as the improved tips land.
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

### Branch-tip improvements committed locally

| Branch | Commit | What changed |
|---|---|---|
| `PR-ci-paths` | `27289cc` | `canonicalPath` honours the injected platform rules; drive-root test runs on every platform again. |
| `PR-connect-cancel` | `5c047d3` | `_abort` cleared before completion and on failure; success-after-cancel and cancel+timeout tests. |
| `PR-safe-writes` | `64d217e` | `oneAtATime` keys normalized; temp suffix named and shared with the watcher; four new tests. |
| `PR-git-standin` | `e3f9007` | CI step runs `NVIMOS_GIT_TAPES=verify` on Windows against real git. Caveat: the tapes were recorded with Git for Windows 2.46.2; a newer git 2.56.1 produced different answers, so the CI step needs a pinned git or re-recorded tapes. |
| `PR-safe-pick` | `da3df7c` | Tests for a missing final newline and a missing end marker; comment the relay dependency of the `lines` payload. |

### Merge rehearsal

`PR-merge-rehearsal` already contains, in order:

- `PR-proofs`
- `PR-ci-paths`
- `PR-connect-cancel`
- `PR-alt-letters`
- `PR-focus-regressions`
- `PR-history-map`

All merged cleanly. `flutter analyze --no-fatal-infos` shows only the 3 known infos. 118 targeted
tests passed after phase 1; 84 History/shell tests passed after `PR-history-map`.

## In progress

- Phase 2 rehearsal: cherry-pick only the safety tips onto the rehearsal branch instead of merging
  the whole stacks.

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
| `nvimos-ops-merge-rehearsal` | `PR-merge-rehearsal` | Local dry run of the early merge order. |
| `nvimos-ops-ci-paths` | `PR-ci-paths` | Improved. |
| `nvimos-ops-connect-cancel` | `PR-connect-cancel` | Improved. |
| `nvimos-ops-safe-writes` | `PR-safe-writes` | Improved. |
| `nvimos-ops-git-standin` | `PR-git-standin` | Improved. |
| `nvimos-ops-safe-pick` | `PR-safe-pick` | Improvement in progress. |
| other `nvimos-ops-*` | `PR-*` | Waiting for review/merge in the plan. |

## Risks

- GitTape’s saved answers are git-version-sensitive. The CI verify step is only useful if CI runs
  the same Git for Windows as the recordings, or if the tapes are re-recorded for the runner’s git.
- The phase 2 and later rehearsals are in progress; only phase 1 and `PR-history-map` are proven
  clean so far.
- `test/local_merge_test.dart` can exceed the repo’s 11 s per-test limit on this machine (~20 s on
  one untouched case). Run it with a raised timeout before treating a timeout as a regression.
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

- 2026-12-08: `merge.md` and the review branch created; four improvements landed; rehearsal green;
  push blocked.
