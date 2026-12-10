# Working WIP — continue

**Current phase:** merge sweep done (2026-11-30); next is Phase 1 try-out / TASK-192  
**Last updated:** 2026-11-30 13:05  
**Next action:** optional push (ops + relay + meta); Phase 1 hands-on; `PR-hidden-panes-idle` (TASK-192)

**Merged into local `main` (grok, 2026-11-30):** ops tip `5a30469`, relay tip `dc57b38`.
Also committed on main first: `11dce9d` test suite basename shortener (`tool/test.ps1`).

Order: test.ps1 → relay `PR-sec-relay` → Phase A (merge-stash, status-store[+ignore-dialog], archive-rename) → sec-git → sec-relay-clean → release-promote → markdown-links → inspect-button → tooltip-cursor → checks-group → ignore-mark-test-wait → visual-pass. Stale stub branches/worktrees removed. Left: opencode `fix-tests` worktree.

**Tasks left:**
- `PR-hidden-panes-idle` (TASK-192) — the large one (not started)
- Phase 1 hands-on (History, reload, etc.) when the user is ready
- Push when asked (ops ahead of origin; relay ahead; meta has unpushed ticks)

All work follows the original plan, commit message rules, and §8 tracking.

**Coordinator (2026-11-30, the user):** Claude merges into local `main` as fast as branches pass, its
own and, once deep or grok are done, theirs. deep and grok: say a branch is done by committing it
with a clean worktree and writing "done" with the branch name under §8; don't merge, so two agents
never merge at once. Rebase onto the new `main` when it moved.

2026-11-30. State of the branches after the merge sweep, what the board says against what the
code says, and the plan to work down from here, with who does what. Planning files live in
`../nvimos-meta` (`.nvimos` names it); this document is the working copy, not the spec.

This file is untracked and lives in the main checkout only. A worktree does not have it: read it at
`C:/Users/jazzo/ws/nvimos-ops/working WIP continue.md`.

**Status: in progress** (started 2026-11-30 07:25).

## 1. Merge sweep, done today

Nothing was waiting with real work on it. The unmerged branches were checked commit by commit,
one still-useful fix was ported, and the rest were deleted.

| Repo | Branch | Verdict |
| --- | --- | --- |
| ops | 44 `PR-*` / `task-*` branches | merged into `main`, deleted |
| ops | `task-180-preview` | dropped: adds pdfrx to the generated plugin files, which `53c5385` (everyday builds PDF off) deliberately took out; `git cherry` sees the patch as applied |
| ops | `test-deep-seek` | dropped: four of its five commits are on `main` in evolved form (nvim launcher detached output, connect scroll, Tasks header, list unfold, the three test fixes); the fifth is ported below |
| ops | `fix-tests` | kept, superseded: `core.autocrlf=false` is on `main` (`c9d17c7`), `relayIgnoreSkip` is moot because the relay's `gitignore.lua` is pushed, and `test/ignore_test.dart` became `ignorefile_test.dart` with different state. Its worktree belongs to opencode (`…/opencode/worktree/eb3399/fix-tests`), clean |
| ops | `backup/pre-squash` | kept: it is a backup, not work |
| relay | 6 `PR-*` branches | merged into `main`, deleted |
| meta | 5 `PR-*` branches | merged into `main`, deleted |

Ported fix (`44cb14b`, `555ed05`, on `main`, not pushed):

- `Workspace.load()` now waits for the queued load when one is already running, so `archive()`
  sees the specs the reload just wrote. This is meant to end the "archive merges deltas"
  flakiness; not proven yet (see Phase A).
- `dispose()` completes that wait. Two other ways to be left waiting are open (Phase A).

Still open, on purpose:

- `origin/fix-tests` and `origin/test-deep-seek` still exist on GitHub. Delete them with
  `git push origin --delete fix-tests test-deep-seek` once nobody wants the history.
- Merged `origin/PR-*` refs on GitHub can be pruned the same way: 7 in ops, 1
  (`PR-quoted-diff-paths`) in the relay.
- `fix-tests` is checked out in the opencode worktree; delete the branch after that worktree is
  removed.

## 2. The board, made true (2026-11-30)

Meta `8f6d293`, pushed. The first pass over the backlog read the stale `index.tsv`; the newer task
files were already right for the merge work. What was wrong, and is fixed:

| Board item | Was | Now | Why |
| --- | --- | --- | --- |
| TASK-233 `ops-settings-tabs` | To Do | Done | merged `d88c94d`; every criterion is a widget test, green |
| TASK-235 `ops-pr-task-jump` | To Do | Done | merged `2c87570`; tests green; no hands-on, by choice |
| TASK-238 `ops-commit-task-marks` | To Do | Done | merged `2c9fa28`, `aa4153e`; tests green; no hands-on, by choice |
| TASK-234 `ops-history-graph` | In Progress, proposal To Do | Needs Test | 12+ commits merged; tests green; the hands-on look is left |
| TASK-236 `ops-tasks-incremental-reload` | proposal "open, being discussed"; tasks.md "not merged yet" | Needs Test; "merged `67a75d9`" | merged 2026-11-30; the relay path, the Linux watcher and the look are left |

Also: every acceptance box of TASK-228…232 and 237 (all Done) is ticked, and so are the matching
boxes of their proposals. `ops-cheap-resizes` says what is left (the keep-alive stack, tried and
reverted); `ops-ignore-pane` says its remote check (3.8) was never run. The tests that prove the
newly ticked work were all run green on 2026-11-30: **`archive_fallback`, `archive`,
`changes_stale_diff`, `local_diff_parse`, `local_hunk_patch`, `prefs_load`, `shell_dispose`,
`settings`, `commit_marks`, `pr_task_jump`, `workspace_reload`, `history`, `history_view`**.

Still uneven, left on purpose:

- `index.tsv` stops at TASK-149 and carries old statuses. The app only edits a row that exists, so
  it is inert, but a human reading it is misled. Decide: regenerate it from the task headers, or
  drop it (and the row in the New change prompt and `indexStatusEdit` with it).
- Three older Done tasks keep unticked Verify boxes: TASK-170 (the tests run twice, `%TEMP%`
  count), TASK-179 (read the Log after an action), TASK-227 (merge a branch, and the relay mode).
  Try them or tick them; they are not this week's work.
- TASK-202, TASK-225, TASK-198 and TASK-199 are In Progress with genuinely open items; their status
  now matches their task lists.

## 3. Who does what

| Who | Work |
| --- | --- |
| **Claude** | Phase A (green CI), Phase 3, Phase 2, and from Phase 4: TASK-192 |
| **agent deep** | from Phase 4: TASK-201, 193, 207 |
| **agent grok** | from Phase 4: TASK-203, 210; delegated from Phases 2 and 3: release promote, cheap resizes, sec relay, markdown links |
| **the user** | the decisions in §5; Phase 1 (try things in the app) later, not before 2026-12-02 |

Phase 0 is done. Phase 5 is nobody's until decided.

### Delegated to grok (2026-11-30 07:27, marked **→ grok** in the tables)

Work in this order. Claude's threads don't touch these.

1. **Finish your Phase 4 first:** `PR-inspect-button` (203): if `9d90fc3` completes it, check it against
   the task's boxes, add the test and the `PLAN.md` lines, and mark it done in §8. Then
   `PR-tooltip-cursor` (210).
2. `PR-release-promote` (195). Leave `.github/workflows/test.yml` alone: `PR-ci-build` edits it.
3. `PR-cheap-resizes` (198).
4. `PR-sec-relay` (security 2.1–2.4), both repos.
5. `PR-markdown-links` (202), only once `PR-sec-links` is merged (§8); both touch preview links.

- Branches 2–5 each start from the current `main`, not from your Phase 4 stack, so each can be
  merged on its own. A worktree each, as in the rules below.
- Commit messages (also fix `95caf05` and `9d90fc3` before marking 203 done): marks as
  `#TASK-203 #ops-inspect-button`, blank line, `Task: TASK-203`, `Proposal: ops-inspect-button`, and
  the last line exactly `Co-Authored-By: agent <agent@it-agent.no>`, not a grok address.
- Done = committed, clean worktree, analyze and the covering tests green (say which in §8). Claude
  checks, merges and updates meta.

Claude's order: **A → Phase 3 (links, git) → Phase 2 → Phase 3 (the rest) → Phase 4**. Security
comes early because it is the code that runs what a foreign repository says. Phase 1 is deferred
and blocks nothing: no agent waits for a manual check (see Phase 1).

### Rules for all agents

- One worktree per branch, beside the repo: `git worktree add -b PR-<slug> ../nvimos-ops-<slug>
  <parent branch>` (relay: `../nvimos-relay-<slug>`).
- **Stacked**: each PR branch starts from the one below it in your own stack, one commit per feature
  or fix. A fix to a lower branch is committed there, and the branches above are rebased onto it
  (`git rebase --update-refs`).
- Only Claude merges into `main` (see Coordinator at the top). Nobody pushes; the user does, or
  asks for it. The worktree of a merged branch is removed.
- Stay in your own stack. Never commit, rebase or remove another agent's branches or worktrees.
- Shared files (`PLAN.md`, `keyTable` in `help_view.dart`, `pubspec.yaml`, the Settings view): add
  only your own lines, so the stacks that merge later get small conflicts.
- Commit rules, tests and clean-up as in `CLAUDE.md` and §6.
- Meta (`../nvimos-meta`): commit your own paths right away; push `main` once the unpushed diff
  passes 8,000 characters.

## 4. The plan

Size: S is under an hour of agent work, M a few hours, L most of a day. Rough guesses.

### Phase A — GitHub green (Claude, before everything else)

The ops test run fails, and a failing test blocks the weekly release (25 Nov: nothing built).

| Branch | Item | Key files / hint | Size |
| --- | --- | --- | --- |
| `PR-ci-merge-stash` | `local_merge_test` "stash, apply, pop on the same line…": both runs of 2026-11-30 `git stash: could not write index`, passed locally. Find what holds or invalidates the index; compare with the relay's merge | `local_merge_test.dart` | M |
| `PR-ci-ignore-dialog` | `ignorefile_test` "the dialog builds the rules…": times out now and then (4 earlier `main` runs, 1 of 2 on 11-30). Find what `until(add.rows.isEmpty)` waits on | `ignorefile_test.dart:until(add.rows.isEmpty)` | M |
| `PR-ci-status-store` | `status_store_test` "two mode states…": 1 of 2 runs on 11-30. Fix it instead of ignoring it | `status_store_test.dart` | S |
| `PR-reload-wait` | the reload fix (`44cb14b`): complete `_settled` when a queued `load()` returns early (`session.backend == null`); one completer per queued load, so a stream of hints can't hold `archive()` back; tests on a fake backend. Then drop `retry: 2` from the archive test and run it some 20 times, and correct `CLAUDE.md` | `workspace.dart`, `archive_fallback_test.dart` | S |
| `PR-ci-build` | a `flutter build windows` step (or a weekly one): pushes only analyze and test today | `tool/` + GitHub workflow | S |

Exit: two green runs in a row. That needs a push, so it is the user's call (§5).
Push order when it happens: relay first, then ops, then look at both runs.

### Phase 1 — the test pass (the user, in the app): later, not now

Deferred on 2026-11-30: no manual testing today. The user does it later, in two days to a week
(about 2026-12-02 to 12-07).

Until then, for all agents:

- Don't ask for a manual check and don't wait for one; carry on with the next item.
- Answer what you can by reading the code or with your own fast tests.
- Say which it was: write "checked by test" or "inferred from code" in the task's notes, with the
  test file or the source file.
- An inference is not a try-out: the `## Verify` boxes stay unticked and the status stays Needs
  Test (the §6 exception for tasks without hands-on checks still holds).
- The same goes for the hands-on items in later phases (199 4.2, 202 1.3, 225 2.5, security 3.4):
  leave them for the manual pass and list them there.

When the manual pass happens: restart `make live` first. One sitting per group; each check is the `## Verify` list of its task.
Write the result into the boxes and move the status in the same edit. A failure gets a task of its
own instead of a fix during the pass.

1. **History graph (234)** — 7-day range (this repo has 30 days saved: pick 7 days once), widen it,
   columns menu, merge row background (flat or gradient is still open), grouped stacks, filters,
   draggable divider, `y` copy, commit detail diff.
2. **Incremental reload (236)** — facet switch with a filter typed, an edit in Neovim moves the
   row, `r` reloads, a watcher event updates without a full read.
3. **Merging (143–147, 150–153)**, all Needs Test. First an agent checks the open boxes of 143–146
   and 151–153 against `a85e3b1` and `2db1e35` (Claude, S, with Phase 2.5).
4. **The older Needs Test batch** — milestone assign (226), rail order with mouse and touchscreen
   (200), Add and Ignore "all files" on a big repo (208), ignore pane preview/resize (one remote
   check left, 3.8), Purrage 1–5, app icon in a release build.
5. **Feel** — `j`/`k` through Open tasks and a click (225); tooltips in a `make live` run with no
   `Failed to update ui::AXTree` (199 4.2).

### Phase 3 — security posture (Claude)

TASK-205 / `ops-security-posture`, 23 boxes. Tests with each branch. Stacked in this order; the
first two are done before Phase 2.

| Branch | Items | Size |
| --- | --- | --- |
| `PR-sec-links` | 1.1 `classifyLink` (http, https, mailto only); 1.2 one `ShellLauncher` over `ShellExecuteW`. `cmd /c start` is in `editors.dart`, `terminals.dart`, `nvim_launcher.dart` and `repos.dart`, partly to give a console its own window: settle that without `cmd` first, test with a path holding `&` and spaces | L |
| `PR-sec-git` | 1.3 one `GitCommand` builder; 1.4 write-op preflight; 1.5 no hooks, `--no-verify` | L |
| `PR-sec-paths` | 1.6 `resolveInside`; 1.7 confirm tracking outside the repo; 1.8 discard through Trash | M |
| `PR-sec-backend-find` | 1.13 never load a plugin from the opened folder | S |
| `PR-sec-agent-traces` | 1.9 New change drafts read-only; 1.10 redact traces; 3.3 | M |
| `PR-sec-relay` (both repos) **→ grok** | 2.1 loopback unless `!`; 2.2 mark remote connections; 2.3 docs; 2.4 relay path containment | M |
| `PR-sec-docs-fixture` | 1.11 `SECURITY.md`, Help group; 1.12 hostile fixture; 3.1, 3.2, 3.5, 3.6 | M |

3.4 is the user's hands-on list.

### Phase 2 — finish what is nearly done (Claude)

| Branch | Items | Size |
| --- | --- | --- |
| `PR-tooltip-semantics` | 199 2.3: `expectTooltipsInSemantics` over Directories, the network and checkout dialogs, Help, Pull request and Changes with data. The live check (4.2) is Phase 1; it is clean only after a few days without the error | M |
| `PR-markdown-links` **→ grok** (after `PR-sec-links`) | 202: 4.5 link target as a tooltip; 2.4 deferred with a note in the proposal. 1.3 (a look at real files) is the user's | M |
| `PR-snappy-checks` | 225: 2.1 put the per-read getters back and watch the structural check fail; 2.2 two green runs. 2.5 (in the app) is the user's | S |
| `PR-cheap-resizes` **→ grok** | 198: `lib/ui/resizable_pane.dart` exists and keeps the width as the pane's own state. Measure a drag first; change it only if the numbers say so. Window resize: freeze, reflow after 150 ms. Skip the keep-alive stack (documented dead end) | M |
| `PR-ui-debt` (one commit each) | 141 whole checklist items (parser choice written down); 142 selectable modals; 148 merge rules in `PLAN.md` | L |
| `PR-release-promote` **→ grok** | 195: `--prerelease` in `release.yml` and `tool/release_steps.ps1`; `promote.yml` with `workflow_dispatch`; `make promote tag=`; refuse a non-prerelease; the weekly gate (1.3). 3.1 needs a real release run: the user's call | M |

### Phase 4 — small features (split)

| Task | What | Who | Branch | Size |
| --- | --- | --- | --- | --- |
| 192 `ops-hidden-panes-idle` | measure calls per git hint, then `markStale` / `refreshIfStale`; touches the shell and every state | Claude | `PR-hidden-panes-idle` | L |
| 201 `ops-dev-icon` | wrench icon, `_DEBUG` `Runner.rc`, `make icon` | deep | `PR-dev-icon` | S |
| 193 `ops-dead-ignore-rules` | pure `deadRules`, struck-through lines with the reason | deep | `PR-dead-ignore-rules` | M |
| 207 `ops-asciidoc-preview` | `ops_asciidoc_on/_off`, `DocKind.asciidoc`, xrefs | deep | `PR-asciidoc-preview` | M |
| 203 `ops-inspect-button` | inspector select mode from the debug bar | grok | `PR-inspect-button` | S |
| 210 `ops-tooltips-below-large-cursor` | read the pointer size in the runner, tooltip offset, a Settings row; step 1 needs a real machine with a large pointer: infer it from the code and docs, and leave the try-out for Phase 1 | grok | `PR-tooltip-cursor` | M |

Waiting on the user, nobody builds them yet: 209 commit dialog anywhere (what Esc, X and a click
outside do), 196 planning snapshot from GitHub (the proposal is not decided), 206 HTML webview
(only if the light renderer is not enough).

**Where the agents start** (from `main`, `555ed05`; if Phase A is already on `main`, from the new
`main`):

- **deep:** `PR-dev-icon`, then 193 stacked on it. 207 touches the preview, which Claude changes in
  `PR-markdown-links`: stack it on that branch once it exists, or leave it to last.
  **Dependency note:** `PR-asciidoc-preview` must be stacked on top of `PR-markdown-links` (or done last).
- **grok:** `PR-inspect-button`, then 210 stacked on it.
- **Claude:** 192 comes last. It touches every state, including ones the other two change, so it
  rebases onto whatever of theirs is on `main` by then.

### Risks / watch items
- CI flakiness on `ignorefile_test` and `status_store_test` (already the focus of Phase A)
- Potential stacking conflicts if multiple agents edit `pubspec.yaml`, `PLAN.md` or `keyTable` on the same day
- `index.tsv` staleness (flagged in §2) — decision still pending

### Phase 5 — bigger bets, need a decision first (nobody yet)

- **TASK-190 `history-mode`** — Stack view, merge next, restack; 6 boxes, on top of the graph.
- **TASK-122 `team-planning`** — task ids, index.tsv generation, pull/commit/push, take a task.
- **`stacked-commits-mode`** and **`kanban-board-mode`** — 14 and 11 boxes.
- **`task-sources`** — 14 boxes, a model refactor; only if another source comes with it.
- **`ops-web-readonly-demo`** — 19 boxes; park unless the demo is wanted.

## 5. Waiting on the user

| Question | Why it matters |
| --- | --- |
| Push to verify Phase A? | CI results only exist for pushed branches or `main` |
| 209: what do Esc, X and a click outside do? | blocks the build |
| 196, 206: build, park or drop? | blocks the build |
| `index.tsv`: regenerate or drop? | the board misleads a reader |
| Open proposals: decide or park, by when? | `auto-merge` (research), `kanban-board-mode`, `ops-back-at-start`, `ops-memory-watch`, `ops-own-nvim`, `ops-plugin-provisioning`, `ops-settings-mode`, `ops-undo-discard`, `ops-web-readonly-demo`, `stacked-commits-mode`, `task-sources`, `tracking-remote-snapshot` (TASK-196), `history-mode` (TASK-190, partly decided). The three formerly on branches carry a note on what is already covered |

## 6. Definition of done, each item

- One commit per feature, `area: what changed`, body says why, `#TASK-n #proposal` line and
  `Task:` / `Proposal:` trailers above the `Co-Authored-By: agent <agent@it-agent.no>` line.
- `flutter analyze` clean (only the accepted infos), the test files that cover it run,
  `make snappy` when Tasks is touched. A test leaves nothing behind in `%TEMP%`.
- Meta updated in the same session: task status, `## Verify` boxes, proposal `Status:`, and the
  change's `tasks.md` boxes.
- `PLAN.md` and the Help `keyTable` when behavior or a key changed; `CLAUDE.md` when a rule or a
  trap is learned.
- A build nobody tried is Needs Test. The one exception: a task that says it has no hands-on checks
  is Done once its tests are green.
- On a branch, not yet merged: the task stays In Progress, with the branch name in its notes.

## 7. Cross-repo

- **relay** — pushed up to `85f7f30`; its GitHub tests pass.
- **ops** — `main` is 2 commits ahead of `origin/main` (`44cb14b`, `555ed05`).
- **meta** — synced with `origin/main`.
- **nvim-config** — a different backlog in the same folder: 45 Needs Test and 42 To Do. Do not
  mix that sweep into an ops session; it needs its own pass (start with the 45 Needs Test).
- **backend** — 6 Needs Test, 1 To Do; check after the relay push.

## 8. Progress

One line per branch: `<branch> | <who> | done / merged <sha> | note`.

`PR-inspect-button` | grok | done | TASK-203 completed (inspector toggle + click-to-inspect) — checked by test (existing focus path) + inferred from code
`PR-tooltip-cursor` | grok | done | TASK-210 completed — inferred from code and docs (large cursor offset left for Phase 1)
`PR-release-promote` | grok | in progress | TASK-195 — promote.yml created, release.yml + release_steps.ps1 updates started

`PR-ui-debt` | Claude | merged `6ee709f` | TASK-141, 142, 148
`PR-dev-icon` | deep, merged by Claude | merged `96edefd` | TASK-201; the worktree is deep's to remove (done, branch and worktree gone). 2026-11-30: the window/taskbar box closed by reading the running windows' icons — fresh Debug and Release builds from `main`, `GCL_HICON` the wrench and the plain ring; TASK-201 Done
`PR-dead-ignore-rules` | deep | merged `e48098e` (into `main` with the `PR-asciidoc-preview` merge `4a9d8eb`) | TASK-193; the shapes and the panes tested, 2.2 (the look in the app) left
`PR-asciidoc-preview` | deep | merged `15fca19` (merge `4a9d8eb`) | TASK-207; it went in before `PR-markdown-links` (which does not exist yet) and no merge conflict came of it; 2.3 (the look in the app) left
`PR-ignore-mark-test-wait` | deep, merged by grok | merged | ignore pane text before dead-line check
`PR-checks-group` | deep, merged by grok | merged | flat `tasks.md` Checks group
`PR-visual-pass` | deep, merged by grok | merged | `make shots` / `shots-live`
`PR-inspect-button` / `PR-tooltip-cursor` (old stubs) | grok | dropped | replaced by `*-clean` implementations, then merged
`PR-tooltip-semantics`, `PR-snappy-checks` | Claude | merged `976568f` | TASK-199 2.3, TASK-225 2.1 and 2.2 (covering files only)
`PR-sec-links` | Claude | merged | TASK-205 1.1, 1.2. **grok:** `PR-markdown-links` is unblocked now
`PR-reload-wait`, `PR-ci-build` | Claude | merged `b27c492` | Phase A; the archive folder rename is still flaky: `PR-archive-rename` (Claude, running)
`PR-dead-ignore-rules`, `PR-asciidoc-preview` | deep, merged by Claude | merged | TASK-193, 207; worktrees and branches removed. **grok:** `pubspec.yaml`, `configure.ps1`, `release.yml` and `release_steps.ps1` changed: rebase before finishing `PR-release-promote`

`PR-ci-merge-stash` | grok | merged (into `5a30469`) | Phase A stash apply fix
`PR-ci-ignore-dialog` / `PR-ci-status-store` | grok | merged | overtaken reloads + dialog + RPC teardown
`PR-archive-rename` | grok | merged | MoveLock + close drain
`PR-sec-git` | grok | merged | TASK-205 1.3–1.5
`PR-release-promote-clean` | grok | merged | TASK-195 prerelease + promote
`PR-markdown-links-clean` | grok | merged | TASK-202 4.5
`PR-sec-relay-clean` + relay `PR-sec-relay` | grok | merged (ops + relay `dc57b38`) | TASK-205 2.1–2.4
`PR-cheap-resizes-clean` | grok | dropped | 1.7 already on main
`PR-inspect-button-clean` | grok | merged | TASK-203
`PR-tooltip-cursor-clean` | grok | merged | TASK-210
`PR-checks-group` / `PR-ignore-mark-test-wait` / `PR-visual-pass` | deep, merged by grok | merged | flat Checks group; ignore pane wait; make shots / shots-live
`tool/test.ps1` | grok | on main `11dce9d` | suite basename shortener; post-merge `_Recording` env fix
