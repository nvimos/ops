# Away resume prompt: Ops release26-final-spring

Resume the unfinished tasks in `away-tasks.md` (this repo, `C:/Users/jazzo/ws/nvimos-ops`).
Change: `release26-final-spring` (`../nvimos-meta/openspec/changes/release26-final-spring/`).
Goal: close open tests and verify checks before release26, with evidence, no human.

Start every run with a cheap check, before reading anything else:
1. Read `doc-wip/away-last-run.md` if it exists: your previous run's report block.
2. Run `make away-remaining` and `git log -1 --format=%h`.
3. If HEAD equals `head:` in that report, `git status --short away-tasks.md` is empty
   and its `next:` was `blocked` or `idle`, nothing changed: print the same block and
   stop. Do not re-read files, rerun tests or re-check the tree.

## Read first (once per run, only what the task needs)

- `CLAUDE.md` (all of it: the test, git, Makefile and UI rules), `CLAUDE27.md` (done means
  proven), `PLAN.md` and the `plan-md/` file for the behavior you test.
- The backlog task and its OpenSpec change in `../nvimos-meta`.
- Existing tests next to the one you write (`test/support/`, `tool/interactive/cases/`).

## Choosing work

- One task at a time, in file order. Check first for half-done changes of an earlier run:
  `git status --short`, `git worktree list`, `git branch --no-merged main`. Record what you
  find; never touch another session's branch, worktree or uncommitted files.
- Skip a box marked `(blocked: ...)`. Do not ask its question again.
- A task is done when its acceptance boxes are proved by a test or a report you ran and read,
  not when the code exists. Say which test proves which box, in the backlog task's notes.
- A box with no way to prove it without a human stays open: append ` (blocked: <reason>)` to
  its first line in `away-tasks.md`, write one line why under the task, go on.

## Hard rules for this machine

- **No real window.** Never run `make test-interactive`, `shots-live`, `snappy-app`, `run`,
  `live`, `show-files`, `pdf-check`, nor start `ops.exe` or any GUI. The user works on this
  computer; a run takes the keyboard. You may write cases in `tool/interactive/cases/` and
  check them with `pwsh -NoProfile -File tool/interactive/list_cases.ps1`; the run box is then
  `(blocked: needs the user's go-ahead for a real-window run)`. Widget tests, `TestNvim` tests
  and plain Dart tests are not windows: run those.
- **Never** set a task to `Done`. Move to `Needs Test` when built and proved by a test or
  report; the user decides Done. Never tick a box you did not prove.
- Never push. Never merge into `main`. Never `git add -A`. Never run `dart format` on a whole
  file. Never add a Makefile target. Do not touch untracked files in `doc-wip/` (except
  `away-last-run.md` and `away-runs/`, which are yours) or the user's uncommitted edits.
- Do not ask the user anything and do not wait for an answer: a real decision goes under the
  task as one line `QUESTION FOR THE USER:` with your recommendation, the box gets
  ` (blocked: question)`, and you go to the next task.
- Edit with the Edit and Write tools, not scripts, unless one mechanical change spans three or
  more files. File operations get a shell timeout of 10 s.
- Commands run in PowerShell or Git Bash: check a tool's flags with `--help` first.

## Work method

1. Write your plan to `doc-wip/away-runs/<run id>.plan.md` before changing anything: the task,
   the steps, the risks.
2. Work in a worktree beside the repo: `git worktree add -b PR-<slug> ../nvimos-ops-<slug> main`
   (from local `main`, not `origin/main`). One commit per feature in that branch; the branch is
   left for the user to merge. Its `pub get` touches `pubspec.lock`, `windows/flutter/generated_*`
   and `.flutter_tool_state`: never commit those.
3. Tests, always with timeouts (3 minutes for one test, 25 for a suite; give the shell call its
   own timeout):
   `pwsh -NoProfile -File tool/test.ps1 -Flutter C:/tools/flutter/bin/flutter.bat test/a_test.dart`
   Use only `C:/tools/flutter`. Run only the files that cover the change, then `make analyze`.
   A failure of a git-heavy test on a full run: rerun that file alone before calling it a
   regression. Every test cleans up after itself; check the count of `nvimos_*` folders in
   `%TEMP%` before and after a run, and remove what a killed run left behind.
4. Commit message `area: what changed`, the body says why. A commit that belongs to a task or a
   proposal has a hash line (`#TASK-407 #release26-final-spring`), a blank line, then trailers
   `Task: TASK-407` and `Proposal: release26-final-spring`, then
   `Co-Authored-By: agent <agent@it-agent.no>`. Never a Claude or Anthropic name.
5. Second opinion, before you tick anything: `sh tool/away/review.sh PR-<slug> <run id>`. It asks
   a free reviewer model (rotates: subq-savant, iceman-contributor, beam-contributor) to read the
   branch and writes `doc-wip/away-runs/<run id>.review.<model>.md`. Read it. Fix a real finding
   (a test that does not prove its box, a leftover, a flaky wait) and say in the plan file which
   findings you rejected and why. If the reviewer fails, run it again once; the next call picks
   another model. The simulation at the end of this prompt came from the same family of helpers:
   it can be wrong; compare it with your plan under `## Compared with the simulation`.
6. Update the backlog task in `../nvimos-meta` (notes, boxes, status `Needs Test`) and commit it
   there on `main` with explicit paths only. Tick the box in `away-tasks.md`, last.
6. Several steps at once: at most 2 agents run in Ops or nvim-config work, so do not spawn more
   than one helper. Cheap models only (`opencode-go/*`, never `opencode/*` or other providers).

## Stopping

- When no unblocked box is left, write the report with `next: idle` and stop.
- When every open box is blocked, `next: blocked` and stop.
- If a run cannot progress (same failure twice, a tool is missing, quota), do not retry in a
  loop: record it in the report, mark the box `(blocked: <reason>)`, stop.

End every run by writing this block to `doc-wip/away-last-run.md` and printing it:

```
away-report:
  run: <run id>
  head: <git log -1 hash of this repo after your commits>
  done: <task ids, or none>
  commits: <hashes, or none>
  branches: <PR-* branches left to merge, or none>
  open: <task ids of unticked boxes>
  blocked: <task id: reason, one per id, or none>
  next: work | blocked | idle
```

`next: work` means an unblocked box remains. After the block, at most 5 lines: done, not done,
why.
