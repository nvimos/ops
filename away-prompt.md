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
- "Proved" means a named test or report that you ran, that passed, and that checks the box's
  claim (not only that code exists). A build box ("X returns ...") is proved by the passing
  test that exercises it; name the test file and case in the task's notes.
- A stale exe stops the interactive harness: run `make dev` once (it is slow; use a shell
  timeout of 10 minutes, in the background) before the first window run. A worktree or branch
  left by an earlier run is half-done work: check `git status` in it and reuse it.
- A task is done when its acceptance boxes are proved by a test or a report you ran and read,
  not when the code exists. Say which test proves which box, in the backlog task's notes.
- A box with no way to prove it without a human stays open: append ` (blocked: <reason>)` to
  its first line in `away-tasks.md`, write one line why under the task, go on.

## Hard rules for this machine

- **Real windows are allowed in this experiment** (see `doc-wip/experiment-agents-test-everything.md`; the user, 2026-12-19: agents test
  everything; part of the future harness proposal). The user is away: you may run
  `make test-interactive` (`case=verify-*`, needs `make dev` first when the build is stale),
  `shots-live`, `snappy-app`, `pdf-check` and the app itself, one run at a time (the harness
  holds a lock; a second run waits). Each run has a timeout (20 s per case, 25 minutes in all),
  runs from a console you leave alone, and closes what it opened: no stray `ops.exe`,
  `nvim --clean` or `flutter_tester` processes afterwards (stop only the ones your run
  started, by pid). Read `tool/interactive/README.md` first. Record in the task what each run
  proved, with the report path under `results/verify/`. If the user returns, a run in progress
  finishes, then stop starting new ones when `doc-wip/stop-windows` exists. This permission
  is for this session's experiment; it does not change `CLAUDE.md`.
- Models: the model named in the first line of this prompt built this run (one of the free contributor models, rotated per run; deepseek flash is the last resort). If a model fails from quota
  or tokens, the run tries the next model of the chain (a free contributor, deepseek flash last);
  record any failed attempt in the report.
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

1. **Analyse before you start, in three steps. Change nothing but the plan file until step 1c
   is done.**
   - 1a. Write your own plan to `doc-wip/away-runs/<run id>.plan.md` first, without reading
     the simulation at the end of this prompt: the task you take and why, the steps, the
     risks, the boxes you expect to prove and how.
   - 1b. Then read the simulation at the end of this prompt (another model, or the PM, read
     this prompt and guessed what you should do; it can be wrong). Add `## Compared with the
     simulation` to the plan: each point where the two differ, who is right and why (check
     the repo, not your taste), and whether the simulation helped (yes, partly, no).
   - 1c. Add `## Reconciled plan`: one task, the steps, what you took from the simulation and
     what you rejected. Only then start the task. A difference you cannot settle from the
     repo is a decision for the user: record it as a question (see Decisions above).
   The scripts archive this prompt in `.prompts/` and log the spawn in `away-progress.md`;
   do not write those two yourself.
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
5. Second opinion, before you tick anything: `builder=<your model id> sh tool/away/review.sh PR-<slug> <run id>`. It asks
   a free reviewer model (rotates: subq-savant, iceman-contributor, beam-contributor) to read the
   branch and writes `doc-wip/away-runs/<run id>.review.<model>.md`. Read it. Fix a real finding
   (a test that does not prove its box, a leftover, a flaky wait) and say in the plan file which
   findings you rejected and why. If the reviewer fails, run it again once; a later call picks
   another model (the reviewer rotates by the minute of the hour). The simulation at the end of this prompt came from the same family of helpers:
   it can be wrong; compare it with your plan under `## Compared with the simulation`.
6. Update the backlog task in `../nvimos-meta` (notes, boxes, status `Needs Test`) and commit it
   there on `main` with explicit paths only. Tick the box in `away-tasks.md`, last.
7. Several steps at once: at most 2 agents run in Ops or nvim-config work, so do not spawn more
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

## The verify suite (TASK-414, added 2026-12-19)

A test that proves a Verify box goes in `test/verify/verify_task_<n>_test.dart`, starts with
`@Tags(['verify'])` and `library;`, and runs with `make test-verify` (`task=<n>`). `make test`
leaves the tag out. A one-off adds `'oneoff'` to the tags and `// retire: after <yyyy-mm-dd>,
<reason>` as the first line. A test that guards a rule stays a regression check (no `oneoff`).
`test/verify_dir_tags_test.dart` fails on an untagged file there. A proving test written before
this section existed is moved and tagged by TASK-416, not rewritten. Read `test/verify/README.md`.
