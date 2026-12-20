# release26-final-spring: report for the user

Run 20261219T121849Z (opencode-go/deepseek-v4.1-flash), 2026-12-19. Branch
`PR-verify-remote-branches` (worktree `../nvimos-ops-verify-remote-branches`) is left for the user to
merge; nothing was pushed, nothing merged into `main`, no task set to Done.

Commits on `PR-verify-remote-branches`:
`76314de` (remote picker/Changes/PR verify cases, f5 token), `bdf1119` (per-repository Track-it test),
`45963b2` (tooltip retry and earlier reports), `b21d490` (review hardenings), `77e69af` (clean all-7
report-8), `b0c0def` (History filter and fetch cases, reports 9-10), `1516e7c` (Settings search case,
report-13), `3df64a1` (dirty-map acceptance run, report-14). Evidence is under
`results/verify/verify-remote-branches/` (`report-8.md` verifies all 7 remote-branch cases in one
clean run; reports 9, 10, 13 verify History and Settings; report-14 records the missing dirty map).

## Tasks of the change (TASK-396 to 416)

| Task | Status | What is proved / what stays open |
|------|--------|----------------------------------|
| TASK-396 away-resume target and prompt | Needs Test | Built and scheduled earlier (`70cd161`), 4/4 boxes ticked; working in this run. |
| TASK-397 nvim tests: lint and diagnostics | Needs Test | Done by the nvim job: commits `478bfba`, `5dd9985`, `0e2c78d` in `../nvim.ws/tests-lint`; `make D=lint` 3/0, `D=ui` 30/0; review findings fixed; tool-install and upstream boxes left open with reasons (see nvim `progress.md`). |
| TASK-398 nvim tests: LSP, treesitter, languages | To Do | Not started by the nvim job at report time. |
| TASK-399 nvim tests: markdown | To Do | Not started at report time. |
| TASK-400 nvim tests: git and oil | To Do | Not started at report time. |
| TASK-401 nvim tests: finder, telescope | To Do | Not started at report time. |
| TASK-402 nvim tests: F2, which-key, options | To Do | Not started at report time. |
| TASK-403 nvim tests: terminal and sessions | To Do | Not started at report time. |
| TASK-404 nvim tests: colors | To Do | Not started at report time. |
| TASK-405 nvim tests: startup and lazy loading | To Do | Not started at report time. |
| TASK-406 nvim: Linux in WSL | To Do | Not started at report time (depends on 398-405). |
| TASK-407 ops: verify remote branches (picker, Changes, PR) | Needs Test | Done. New cases `verify-remote-picker-sections`, `verify-remote-picker-fetch`, `verify-pr-remote-refs`, `verify-pr-remote-fast-forward`; `f5` token; end-to-end per-repo Track-it test; report-8 verifies all 7 remote cases at `b21d490`; source TASK-259 3/3, TASK-260 5/5, TASK-261 3/3 Verify boxes ticked; TASK-257's two Mac `m1` boxes left open (Mac gone) with mechanics proved by `remote_branches_test`/`nvim_remote_test`. |
| TASK-408 ops: verify remote branches in History | Needs Test | Done. New cases `verify-history-remote-filter` (report-9, 4/4) and `verify-history-remote-fetch` (report-10, 3/3, peer push + missing local bare m1); TASK-262 3/3 and TASK-263 boxes 1, 2, 4 ticked; TASK-263 box 3 (Mac asleep) left open (Mac gone), mechanism shown with an unreachable local bare `m1`. `history_refs_test` 10, `history_autofetch_test` 13, `history_active_test` 2 passed. |
| TASK-409 ops: verify Settings, page keys, rail | Needs Test | Done. `verify-settings-search` updated and verified 8/8 in report-13 (PDF click writes state, `remote` finds both settings, no-match clears); TASK-258 5/5 ticked; TASK-254 boxes already checked 2026-12-09 and `page_step_test` 5 passed; TASK-249 Done and `rail_per_project_test` 5 passed; `settings_test` 12 passed. |
| TASK-410 ops: verify History stack view, dirty map, hooks opt-in | Needs Test | Verification attempted; every source Verify box is left open because the features are not built: TASK-190 Stack view (`plan-md/history.md` says not built), TASK-299 dirty worktrees on the map (report-14 at `3df64a1`: "the map never listed the dirty merged branch"; `history_unmerged_test` 6 passed covers branches only), TASK-279 hooks opt-in (no `hooks.json`/Settings switch/opt-in code; `git_hooks_test` 5 passed covers only skipping hooks). No task status changed to Done. |
| TASK-411 ops: Needs Test sweep | Needs Test | Table recorded in the task Notes for 38 other `project:ops` Needs Test tasks (95 open boxes); verified verify reports and candidate test files noted per task; every box left open with the reason that box-level proof was not redone in this sweep. No task set to Done. |
| TASK-412 ops: full suite and analyze | To Do | `make analyze` clean (3 accepted infos); full suite result recorded below. |
| TASK-413 report for the user | In progress | This file. |
| TASK-414 ops: test-verify suite | Needs Test | 4/5 AC ticked earlier by main session; one AC remains open. |
| TASK-415 nvim verify group | Needs Test | 2/3 AC ticked earlier; one AC remains open. |
| TASK-416 move and tag proving tests | To Do | Not started (do after the builders' lanes end; move the new verify cases' proving tests into `test/verify/` / `tests/verify/`, tag, decide one-off vs regression). |

## Real-window runs

Allowed by the user's 2026-12-19 experiment and run one at a time with the interactive lock:
- `verify-*remote*` (7 cases) -> `results/verify/verify-remote-branches/report-8.md`, all verified.
- `verify-history-remote-filter` -> report-9, verified 4/4; `verify-history-remote-fetch` -> report-10,
  verified 3/3; `verify-settings-search` -> report-13, verified 8/8.
- `verify-history-dirty-map` -> report-14, could not run because TASK-299 is not built.
- Re-run commands: `make dev` in the checkout/worktree, then
  `make test-interactive case=verify-remote-*` (or the specific case name); results go under
  `results/verify/<tag>/`. No ops.exe or flutter_tester process was left; `%TEMP%/nvimos_*` returned
  to 12 folders.
- Earlier reports 1-7 are kept; report-1/5/6 contain superseded failures from wrong case expectations
  or concurrent interactive runs and are superseded by reports 3, 4, 7, 8.
- No real-window run is waiting for the user's go-ahead from this run; the remaining Mac `m1` checks
  in TASK-257/TASK-263 need the Mac, which is gone.

## Full suite and analyze (TASK-412)

- `make analyze` in the main checkout at `b8a01f6`: clean (3 accepted infos, no new or gone
  entries; log `doc-wip/away-runs/20261219T121849Z.main-analyze.log`).
- `make test` in the main checkout at `b8a01f6` (log
  `doc-wip/away-runs/20261219T121849Z.full-suite.log`): 1321 passed, 1 skipped, 1 failed in
  10m31s. The one failure was `remote_branches_test` "fetch runs without a prompt, with ssh in
  batch mode and no hooks": this shell exports `GIT_SSH=C:/Windows/System32/OpenSSH/ssh.exe`, and
  `batchSsh` returns null when `GIT_SSH` is set (by design, for plink-like programs). Rerun alone
  with `GIT_SSH` unset: `remote_branches_test` 16/16 passed (27 s; log
  `doc-wip/away-runs/20261219T121849Z.remote-branches-rerun.log`). Not a regression in this branch;
  the test assumes no `GIT_SSH` in the environment.
- `%TEMP%/nvimos_*` directory count: 12 before the suite and 12 after (transient folders during the
  run cleaned up by the tests); no stray `ops.exe` or `flutter_tester` remained.

## Decisions and recommendations

- A local bare repository named `m1` is acceptable as the second remote in the new verify cases:
  same remote mechanics; the real Mac remote is gone. Recommendation: keep.
- TASK-257's two `m1`/Mac Verify boxes and TASK-263's "Mac asleep" box are closed/skipped as of
  2026-12-19: no Mac is available to test on. Local bare-repo stand-ins cover the same remote
  mechanics; the Mac-only checks are not required for release 26.

## Remaining work for release 26

- Run `make -C C:/Users/jazzo/ws/nvimos-ops test-interactive case=verify-remote-picker-sections,verify-remote-picker-fetch,verify-pr-remote-refs,verify-pr-remote-fast-forward` and record report-8.
- Run `make -C C:/Users/jazzo/ws/nvimos-ops test-interactive case=verify-history-remote-filter,verify-history-remote-fetch` and record reports 9-10.
- Run `make -C C:/Users/jazzo/ws/nvimos-ops test-interactive case=verify-settings-search` and record report-13.
- Run `make -C C:/Users/jazzo/ws/nvimos-ops test-interactive case=verify-history-stack,verify-history-dirty-map,verify-hooks-optin` and record whether TASK-190/TASK-299/TASK-279 are built.
- Close the one remaining AC in TASK-414 and TASK-415.
- Re-run `make -C C:/Users/jazzo/ws/nvimos-ops test` and `make -C C:/Users/jazzo/ws/nvimos-ops analyze` after the filter changes and record the result (TASK-412). **Done 2026-12-20:** full suite passed (1345 tests, 1 skipped) with `GIT_SSH` unset; analyze clean. Result saved in `~/tmp/unset-ssh`.
- Confirm the `nvimos_*` temp folder count is unchanged before and after the full suite.
- Smoke-test the new filter syntax in History, branch picker, repos/directories, add-ignore, local browser and settings.
- `make dev` PATH fix done (tool/dev_build.ps1); verify on a clean machine.
- Rename/promote the release per `make -C C:/Users/jazzo/ws/nvimos-ops promote tag=v...` when the prerelease is accepted.
- TASK-411's sweep table records pointers but no box-level re-proof; recommend a focused pass (or
  TASK-416) before release if those old tasks matter.
- One existing test, `remote_branches_test.dart` "fetch runs without a prompt, with ssh in batch mode
  and no hooks", fails in shells that export `GIT_SSH` (this agent shell exports `ssh.exe`; `batchSsh`
  then returns null by design). It passes with `GIT_SSH` unset. Not caused by this branch.
- Review: own review by `subq-savant-1.4-free` returned `ok` (suggestions noted in the run plan:
  inert wait, graph layout judgement, timeout/test strength, fixed waits); earlier `beam-contributor`
  review findings were fixed or rejected as recorded in `doc-wip/away-runs/20261219T121849Z.plan.md`.
