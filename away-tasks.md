# Away Team outstanding tasks: Ops, release26-final-spring

Source: `../nvimos-meta/openspec/changes/release26-final-spring/proposal.md` and the tasks named
below in `../nvimos-meta/backlog/tasks/`. The nvim-config tasks (TASK-397 to 406) are in the nvim
config's own `away-tasks.md`, worked by its own job.

`make away-remaining` counts unchecked boxes at column 0 (`^- [ ]`) that are not marked
`(blocked: ...)`. The user or the PM adds tasks; the resume agent ticks a box, after the task is
proved by a test or report and committed. The agent never deletes or rewrites other boxes. No
task is set to Done by the agent: `Needs Test` at most.

## Counted tasks

- [x] TASK-407: verify remote branches in the picker, Changes and Pull request
  (`task-407 - ops-verify-remote-branches-picker-changes-pr.md`; source tasks 257, 259, 260, 261).
  Done when: each Verify box of the source tasks is proved by a widget, TestNvim or plain test
  that ran and passed, or by a verify case that is written and listed (its real-window run is a
  separate box marked blocked), or is left open with one line why; analyze is clean; evidence is
  in the source tasks' notes.
- [x] TASK-408: verify remote branches in History (filter and fetch)
  (`task-408 - ops-verify-remote-branches-history.md`; source tasks 262, 263).
  Done when: as for TASK-407, with fetch proved against a bare repo.
- [x] TASK-409: verify Settings search, page keys and the per-project rail
  (`task-409 - ops-verify-settings-keys-rail.md`; source tasks 258, 254, 249).
  Done when: as for TASK-407; read `verify-settings-search` against the boxes first.
- [x] TASK-410: verify the History stack view, the unmerged map and hooks opt-in
  (`task-410 - ops-verify-history-unmerged-hooks.md`; source tasks 190, 299, 279).
  Done when: as for TASK-407; hooks opt-in is proved by a test whose hook writes a file only
  after the opt-in.
- [x] TASK-411: sweep the other Needs Test Ops tasks
  (`task-411 - ops-needs-test-sweep.md`).
  Done when: the table of task, box, proof is in the task's notes; no status was set to Done.
- [x] TASK-416: move and tag the proving tests of TASK-407 to 411 into the verify suite
  (`task-416 - move-and-tag-proving-tests.md`; suite: `test/verify/README.md`, TASK-414).
  Done when: each proving test is in `test/verify/`, tagged, one-off or regression decided,
  `make test-verify` passes, `make test` no longer runs them. Do this after TASK-407 to 411.
- [x] TASK-412: full suite and analyze before release
  (`task-412 - ops-full-suite-and-analyze.md`).
  Done when: `make analyze` passes, the suite result is recorded with each failure rerun alone,
  and the `nvimos_*` temp folder count is the same before and after. Do this after TASK-407 to
  TASK-411 are done or blocked.
- [x] TASK-413: report for the user
  (`task-413 - final-sprint-report.md`).
  Done when: `doc-wip/final-sprint-report.md` lists every task of the change (TASK-396 to 412,
  including the nvim-config ones: read that repo's `away-tasks.md` and `progress.md`), what is
  proved, what is open and why, the real-window runs waiting for the user with their commands,
  and the guessed decisions as recommendations. Do this last.

## Real windows

Allowed in this run (the user, 2026-12-19, experiment for the future harness): run the new and
existing verify cases with `make test-interactive case=verify-*`, as the prompt says. Each
task above includes its own real-window run; a box is proved by the report in
`results/verify/`. Stop starting windows when `doc-wip/stop-windows` exists.

## Post-release tasks (tracked here for away)

- [ ] TASK-417: no-flashing-terms (away probe console windows) (blocked: question)
  QUESTION FOR THE USER: the files it names (tool/probe/interactive/run.ps1, tool/agents-up.sh)
  live in nvimos-away-team and its workspaces, not in nvimos-ops; recommendation: the away-team
  job owns this fix, this Ops job should not edit that project.
- [x] TASK-418: ops merge view layout and wrapping (PR-merge-view-layout cb28f0b; task Needs Test)
- [ ] TASK-419: away admin permissions and README (blocked: question)
  QUESTION FOR THE USER: which option for `away enable`'s admin rights - README only, or a
  non-elevated fallback? Recommendation: option 3 (detect a disabled scheduled task and offer the
  background run) plus the README (option 1's documentation), so no run warns in a loop.
- [x] TASK-420: history lanes horizontal scroll / drag (PR-merge-view-layout 7b5a4bf; task Needs Test)
- [x] TASK-421: ops tests: silence tap() hit-test warnings unless a test fails (PR-tap-warnings aba4b67; task Needs Test) (blocked: a live session is finishing it)
  Another away session (the timed-out 111727Z run, still alive) is working `../nvimos-ops-tap-warnings`:
  it committed aba4b67 at 13:31 and was reviewing and testing at 13:36. Left untouched; clear this
  marker if that session ends without a result.
- [ ] TASK-423: ops ui: every element the debug bar can name has a descriptive label
  (`../nvimos-meta/backlog/tasks/task-423 - ops-debug-bar-labels.md`; change ops-polish-2026).
  Done when: the commit element of Pull request is named in the debug bar, the audit list of other
  unnamed focusables is in the task notes (each labeled or with one line why not), CLAUDE.md carries
  the rule, analyze is clean.
