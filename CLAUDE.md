# Ops (nvimos-poc-frontend)

Flutter Windows app, GitHub `nvimos/ops`, exe `ops.exe`; `PLAN.md` and `plan-md/` are the spec
(`PLAN.md` is the index and holds the cross-cutting rules; each behavior is in one file).
Backend plugin: relay (`nvimos/relay`), checkout `../nvimos-relay` (git calls in `lua/nvimos/git.lua`;
`make nvim` puts it on the rtp; the old `../nvimos-poc-backend` is gone).
The original idea files (`~/ws/nvimos-meta/poc-nvim-backend/flutter*.md`) hold main ideas only;
the plan wins where they disagree. Keep them vague (no buttons, no keys) when updating them.
`CLAUDE27.md` holds the rules for verifying agent work (done means proven, use it like a user, a
second grader, one-way doors, corrections become checks): read it before building a change.

## Working with the user

- When the user's intention is clear, do the task directly instead of asking for confirmation.
- Tone and formatting of replies: follow `~/.claude/CLAUDE.md` "Reply voice: Data" and
  "Reply layout" (the user, 2026-12-16).

- Don't add Makefile targets on your own (the user, 2026-12-07). A target needs the project owner
  asking for it, or instructions that clearly imply it. "The project has targets for this kind of
  thing" is no reason, and temporary work gets none: run the command directly. When one seems worth
  having, say why and ask.
- Several pieces of work at once go to forks in the background, each in its own worktree (Git and
  files), so the main thread stays free for the user's input; the main thread merges, answers and
  asks. Report a fork's result in a few lines when it comes back.
- When a batch of work is done and the user asked for it, ask whether to continue with the
  audible wizard (skill `audible-wizard`): one question, `Continue` / `Stop here` (+ `Read
  again`), and a second one with concrete next steps only when there are some to offer.
- A question the user picks "clarify" on: explain each option in plain words, then ask again.
- Untracked notes in `doc-wip/` stay as they are, uncommitted (the user, 2026-12-08): don't ask
  about them, don't list them as open items, don't commit or delete them.
- A milestone's tasks are not moved out or closed for convenience: release26's nvim-config tasks
  (TASK-43, TASK-58) stay and must be completed (the user, 2026-12-14).
- Explain a decision through user scenarios (what I do, what I see, what lands in which file) when
  the user doesn't follow a question.

## Running tests

- **A real window belongs to the user, not an agent.** Do not start `make test-interactive`,
  `make shots-live`, `make snappy-app`, `make run`, `make live`, `make show-files` or `make
  pdf-check` on this machine on your own: each opens the app (and `test-interactive` takes the
  keyboard), so a run interrupts the user, and the test's keys can land in their editor. The user
  being able to use this computer without interruption comes first. Start one only when the user
  runs the command themselves or asks, in that request, for an agent to start it; building or
  changing a test case is not permission to run it. After changing a case, say it needs a run and
  ask. Unattended runs belong in CI (TASK-298, `verify-agent-work`), not on this desktop; GitHub's
  hosted Windows runners have no interactive desktop (`ops-interactive-own-session`), so that needs
  a runner that has one.
- Never wait on a hung test. Every run has a timeout at two levels:
  - per test: `dart_test.yaml` sets `timeout: 11s` (a bare `flutter test`), and `make test` passes
    `--timeout $(test_timeout)` (Makefile, 55s);
    a test that needs longer sets its own `timeout:` explicitly
  - per command: give the shell tool call a timeout of a few minutes, not the 10-minute maximum,
    and run one test file (through `tool/test.ps1`, below) while iterating.
  - file operations (`cat`, here-docs, `sed`, small scripts that write files) get a shell tool
    timeout of 10 s at most: they never take longer.
- Run only the test files that cover the change or feature, not the whole suite; analyze
  (`make analyze`) after every change.
- A path on a file system that cannot resolve links (an OSFMount RAM disk, this machine's `R:`):
  use `resolvedPath` / `resolvedPathSync` (`lib/local/paths.dart`). Fall back to the path as
  written only when it exists: a missing path must still fail, or a real process starts where an
  immediate error belonged, and a widget test waits on it forever (fake async never completes
  real I/O).
- `tool/test.ps1` binds no parameter by position (`[CmdletBinding(PositionalBinding = $false)]`):
  a bare argument is a test file; `-TestTemp` and the rest only by name.
- Run them through the script, so their times are recorded (a bare `flutter test` records
  nothing): `pwsh -NoProfile -File tool/test.ps1 -Flutter C:/tools/flutter/bin/flutter.bat
  test/a_test.dart test/b_test.dart`
  - `-Flutter` is required: without it a file argument fails with "Cannot run a document in the middle
    of a pipeline" (2026-12-14). The `flutter` on PATH is 3.47.9 and fails `pub get` (the project needs
    3.50.0), so always pass the `C:/tools` path
  - the data: `%APPDATA%/nvimos/test-times/` (`store.json`, `runs.tsv`; elsewhere
    `~/.local/state/nvimos/test-times`), never in the repo; `$env:NVIMOS_TEST_TIMES` moves it
  - ask it before running tests to find what is slow: `make test-times` (slowest files, last line
    slowest), `show=cases`, `show=failed`, `history=<test file>`, `filter=<text>`, `n=<rows, 0 all>`
  - times rise on a busy machine; one run is no proof of a gain (`history=` shows the workers)
- The Mac is gone (the user, 2026-12-10: no access to it any more). Don't run `make mac-test`,
  `mac-snappy`, `mac-prune` or any other `mac-*` target: they only fail on ssh. Tests run here
  (`tool/test.ps1`) and on GitHub. The Mac notes under Build notes are history.
- Windows-only tests stay Windows-only (TASK-245, closed 2026-12-14): nothing is replicated to mac or
  linux. The 2027 Q1 follow-ups are TASK-343 (explicit skip in `local_hidden_write_test`) and TASK-344
  (an optional local-pictures test on Linux and macOS).
- Widget tests run on a fake clock: no real sockets or `await` on real I/O in the test body (it
  never completes), no `pumpAndSettle` with a repeating animation or timer (spinners, retry
  timers). Use `pump(duration)`. For real Neovim in a widget test, do the I/O inside
  `tester.runAsync` (see `test/tasks_view_test.dart`).
- Tests that need Neovim are plain `test()`s with `TestNvim` (`test/support/nvim.dart`).
- A state that shows a file in more than one step (the ignore panes set the file's text, then read
  the files above it for the dead-line marks) is read by a test only after it settles: wait with
  `until(...)`, not straight after the action. A write returns when its own read finished, but a
  watcher reload can take that read over, and the pane then catches up a moment later — reading it
  early passed alone and failed on a full run (2026-11-30).
- On a full run (2026-11-30, 2 files at a time) a dozen git-heavy tests failed and each one passed
  when its file ran alone: `changes_state_test` (stage a hunk; stage all), `pr_state_test` (merge,
  rebase, narrow to one commit), `local_changes_test` (stage/commit; a clean and a conflicting
  merge), `local_mode_test`, `dirs_flow_test` (filter + Enter), `milestone_assign_test`,
  `ignorefile_test` (a pane read too early, fixed) and `tasks_meta_test` (a planning file's shape,
  fixed). Rerun one file before calling a failure a regression.
- A test cleans up after itself: no fixture, scratch folder or other artifact may be left behind.
  Polluting the temp folder is not acceptable (1,000+ `nvimos_repo_*` folders and 80+ git
  fsmonitor daemons piled up once and slowed the machine).
  - a temp dir a test creates goes through `keepForCleanup(...)` (`test/support/temp_dirs.dart`);
    `test/flutter_test_config.dart` deletes them when the test file is done. `makeRepo()` and
    `TestNvim.start()` already do it.
  - so does everything else a test starts or writes: processes (`TestNvim.start()` registers
    `addTearDown(stop)` itself, so a failing test leaves no nvim), files outside the repo,
    background daemons. Test repos set `core.fsmonitor=false` (the `git()` helper passes it),
    because git's fsmonitor starts a daemon per repo that outlives the test.
  - a new kind of fixture gets its cleanup in the same change, and the test run is checked: the
    count of `nvimos_*` folders in `%TEMP%` is the same before and after.
  - a run that was killed or crashed leaves things behind: remove them (the folders, the headless
    `nvim --clean` processes, the daemons) and don't leave them for the user.
- The whole suite took 16 minutes on this machine when busy (2026-12-08, 4 files at a time; 29
  minutes before the speed work). `workspace_test.dart` "archive merges deltas" was flaky the same way; since `Workspace.load()` waits for the queued load it runs without `retry` and passed 24 of 24 runs of the file (2026-11-30; one run failed in its "edits" test, `connection closed` while connecting). TASK-272 (2026-12-07): `LocalBackend` folder rename retries Windows `Access is denied` (watcher/indexer) a few times, so `archive_fallback_test` "success merges both specs…" should not flake on that; `status_store_test` "two mode states…" still races under file concurrency > 1 and carries `timeout: 30s` + `retry: 2` — a fail of that case alone (`--concurrency=1`) is a real regression.
- Flutter: `C:/tools/flutter` (Makefile `flutter_root`; Makefile variables are lowercase, 2026-11-23, except the exported
  `PUB_CACHE` and `CMAKE_BUILD_PARALLEL_LEVEL`), `PUB_CACHE=C:/tools/pub-cache`. Use only
  this SDK, also for a quick `pub get`, analyze or test. Never `H:/flutter` (an older checkout):
  running it rewrites `.dart_tool/package_config.json` to its framework, and the next hot reload of
  `make live` (built with `C:`) fails on framework/engine mismatches such as `SemanticsRole` not
  exhaustively matched (2026-11-19). Check `"flutterRoot"` in `package_config.json` if a reload
  breaks oddly; `C:/tools/flutter/bin/flutter pub get` repairs it.
- Saved git answers (`test/support/git_tape.dart`, `test/fixtures/git_tapes/`): a few cases of
  `remote_branches_test` replay text recorded from real git, for slow read-only cases only.
  `NVIMOS_GIT_TAPES=verify` compares it with real git, `record` rewrites it. The verify run belongs
  to the extensive tests, run once or twice a year or when git changes, not to every CI run (the
  user, 2026-12-08). A git other than the recording one may answer differently.
- `make test` runs one test file per physical core, not per thread (the user, 2026-12-08):
  `tool/test.ps1` counts them, and `make mac-test` the Mac's; CI passes one per thread, its runners
  have few cores. `test_concurrency=N` overrides. The Neovim tests `pr_state_test` "Down past the last file…" and `status_store_test`
  ("two mode states…", TASK-272 `retry: 2`) failed at 4 and passed one at a time; rerun them with
  `--concurrency=1` before treating them as regressions.
- A test that needs another platform uses `variant: TargetPlatformVariant.only(TargetPlatform.windows)`,
  not `debugDefaultTargetPlatformOverride` with `addTearDown`: the tear-down runs after Flutter's
  check that debug variables are reset, so the test fails.
- A test that runs on one platform only is skipped with `testOn:` or `skip:`, never with an early
  `return`: an early return shows a green tick on the other OS (TASK-343, `local_hidden_write_test`).
- `tasks_meta_test` reads the real `nvimos-meta`, not a fixture: a planning file in a shape the app
  does not parse turns it red with no code change (and `nvimos-meta` is not beside the checkout on
  CI, where the test skips). It was red from 2026-11-28 to 2026-11-30 because four `tasks.md` files
  held their checks in one flat list and `Change.checkGroups` read `##` sections only; a flat list
  now parses as one `Checks` group.
- The user's settings: `Prefs.load()` reads and writes `%APPDATA%/nvimos/state.json` (last seen per
  repo, branch links). A test that shows `TasksView` or touches `Prefs` sets `Prefs.baseOverride` to
  a `keepForCleanup` temp folder; an ad hoc run on a real repo sets `$env:APPDATA` to a temp folder
  (deleted after), so the user's file is never written.
- `make test-widgets` (`tool/visual_pass_test.dart`) is the visual pass over Phase 1's manual checks:
  the real `Shell` over a throwaway repo through the local backend, the real keys and clicks, and a
  PNG per step in `out/visual` (gitignored) with `shots.md`, which says what each one stands for. It
  lives outside `test/` on purpose, so `make test` never writes files; run it with
  `--timeout 180s`. Two clocks: a step waits in `t.runAsync` for the backend **and** pumps the same
  duration, or a load that debounces (the History detail) never fires. Alt+N leaves the keyboard on
  the rail; Enter goes into the mode, and a mode loads what it shows only once it has the keys.
  Its print-true twin is `make shots-live` (`tool/shots_live.ps1`): the built exe (so `make dev`
  first), captured with `PrintWindow` so the title bar, icon and real fonts are in the shot;
  `modes=1,5` walks Alt+<n> then Enter, which takes the keyboard and often fails from a background
  shell (it warns when two shots are identical). No assertions - evidence only.
  Real-window focus cases (live `gi`, Escape then Alt+[/]): `make test-interactive`
  (`tool/interactive/`), not part of `make test`.
- Measuring a Tasks interaction in a widget test
  - a tap on a sidebar entry leaves the keys in the sidebar: `j` then moves the sidebar, not the
    list. Press Right first; check `browser.view` / `selected` before trusting a number (a "26 ms
    per move" on 2026-11-28 was sidebar moves)
  - the view's build runs inside a `LayoutBuilder`, so a phase split (buildScope / flushLayout)
    shows build ~0 and all the cost as layout; profile instead (_For future Flutter projects_)
  - a synthetic repo hides per-item costs that real content shows: measure on the snappy fixture
- `make analyze` (`tool/analyze_baseline.dart`) reads the shrink-only list in
  `tool/analyze_baseline.txt`: warnings and errors fail, a new info fails, and an entry whose info
  is gone must be removed. Today's accepted infos are the `package:flutter/material.dart`
  deprecation in `packages/ops_html_on` and `packages/ops_markdown_on` (Flutter 3.50), and the old
  `prefer_function_declarations_over_variables` info in `test/browser_labels_test.dart:12`.
- New code uses no deprecated APIs (Flutter, Dart, packages): look up the replacement instead. The
  `material.dart` import infos are the one accepted exception, until the move to `material_ui`.

## Verify checks: lasting and one-off

Copied from the OpenSpec change `verify-agent-work` (nvimos-meta), which holds the reasons.

- A lasting check is run every time: what we want checked whenever we build, from the user's seat.
- A one-off check answers one question about one change, then is not run again. It is committed,
  run and, once it passes, retired.
- A retired one-off check is never deleted at once (the user, 2026-12-07): it moves to an archive
  folder, stays 3 months, then is deleted. For the verify cases that is `tool/interactive/archive/`
  (`tool/interactive/README.md`), with the retired and delete-after dates in its `README.md`.
- A result is recorded in the task and the proposal of what was checked, and counts as verified for
  what the check actually did (the user, 2026-12-09); boxes it did not cover stay open.
- Before retiring a check, see what else holds what it guards. If it found a fault and nothing else
  would catch it again, say so and offer a test that does.

## UI code

- Use the typical Flutter names and classes for the elements you create or change (layout, widgets,
  focus, input, and other components): `FocusNode`, `FocusScopeNode`, `Focus`, `Shortcuts`, `Actions`,
  `OverlayPortal`, `RawAutocomplete` and so on. Pick the existing Flutter element that fits the job
  before writing a custom one, and name the custom parts after the Flutter role they play.
- Follow `declarative_ui_guidelines.md`: at most 3 levels of inline layout nesting, `build` under
  50 lines (extract named sub-widgets), lists from data with builders, no logic inside event
  handlers (call a named method or the state object), dumb atoms and molecules that take values
  and emit callbacks.
- A view is a page (State) with named event handlers; the work is in a `ChangeNotifier` under
  `lib/state/` or `lib/tasks/`, which tests can drive without widgets.
- Never look up an InheritedWidget (`SessionScope.read(context)`) in `dispose()`; keep the
  reference from `didChangeDependencies`.
- A label is part of its control: a click on the text next to a button or box does what the button
  or box does (the word beside the sort button, the text of a checkbox). Wire the label into the
  same tap target; the exception is a label that has an action of its own.
- An interactive item shows the pointer cursor (`SystemMouseCursors.click`, the pointing hand) while
  the mouse is over it, so it reads as clickable: buttons, rows that open something, checkboxes,
  their labels, a hidden button like the `+` of a diff block. Always, unless the user says
  otherwise, and set it explicitly on every new clickable (a `MouseRegion` or the widget's
  `mouseCursor`), not by trusting a default; a disabled item keeps the default.
  - exception, by the user: the file rows of the file lists (Changes, Pull request) keep the plain
    cursor, a click on a file is obvious there (`HoverRow(pointer: false)`); folder rows and the
    stage buttons at the end of a row still get the pointer
  - an interactive item also has a tooltip saying what it does
  - inside a `SelectionArea` (the diff, lists) a `Text` brings its own I-beam cursor, which beats an
    outer `MouseRegion`: wrap the button's content in `SelectionContainer.disabled`
  - when the text must stay selectable and still show the pointer (the Worktrees rows), set
    `DefaultSelectionStyle(mouseCursor: SystemMouseCursors.click)` above it: `Text` takes its
    cursor from there, and an inner `MouseRegion` does not win
  - check the new item for both before saying it is done
- Every interactive element you add or change must be nameable in the debug bar: its `FocusNode`
  gets a descriptive `debugLabel`, and a role `focusRoles` (`lib/ui/debug_bar.dart`) has no entry
  for gets one. If the debug bar would show it as unlabeled, the element is not done (TASK-423).
- Mode rail: one plain icon per mode, nothing under it (sub entries made the rail move when they
  expanded; 2026-11-19). The diff views of Pull request and Changes are the view bar
  (`lib/ui/view_bar.dart`) above all their panes: Unified, Split (side by side), Merge. Merge is
  dimmed unless a merge with conflicts is open; the button stays so the bar doesn't change shape.
  A mode with sub views puts their buttons first in the bar, apart from the diff's
  (`ViewBar.views`, `ViewButton`; History: Graph and Unmerged, 2026-12-09); on a sub view without
  a diff, Unified and Split are dimmed (`diffShown: false`).
- Path rows of the ported Purrage modes (Add and Ignore, Repos) follow Purrage's `PLAN.md`: two
  columns, the folder right-aligned in muted monospace with its trailing slash (`PathFolder`,
  `Expanded(flex: 2)`), the base name left-aligned (`PathName`, `Expanded(flex: 3)`), so the names
  line up (`lib/ui/path_cells.dart`). Directory names take Windows Explorer's folder amber
  (`C.folder`). Tests find a path by its base name, not the whole path.
- Hover is input-modality-aware (`lib/ui/input_modality.dart`): a key press hides every hover look,
  and the hover-only controls inside a row, until the mouse moves or a button goes down, so keyboard
  scrolling never lights up the row that slid under a resting mouse. A new hover effect reads the flag
  the way `HoverRow` does; don't drive hover from `MouseRegion.onEnter` alone.
- The ported Purrage modes carry no hover-only row buttons. Add and Ignore keeps its buttons always
  visible (`+`/`−`, the eye for an untracked row); delete and every other row action live in the row's
  right-click menu (`showMenu`), as in Purrage.
  - exception, by the user (2026-11-19): the lines of the Ignore panes keep their hover buttons
    (Dirname, delete) and also get a right-click menu (OpenSpec change `ops-ignore-pane`)
- The shell keeps every mode built in a `ShownStack` (an `IndexedStack` that lays out only the shown
  mode on a resize, TASK-198), each wrapped in
  `ExcludeSemantics(excluding: <not shown>)`. Hidden modes that refreshed sent semantics updates the
  Windows accessibility bridge rejected (`Failed to update ui::AXTree, error: 144 will not be in the
  tree and is not the new root`, hundreds per run). Fix added 2026-11-19, not yet confirmed by a
  mode-switching run.
- The same error from a shown tooltip has another cause (2026-11-20, OpenSpec change
  `ops-tooltip-semantics`). A tooltip's bubble lives in the root overlay; Flutter grafts its
  semantics node under the tooltip's owner (`OverlayPortal`, `traversalParentIdentifier`). When two
  overlay portals (two tooltips in one tappable row, a tooltip and a menu) merge into one semantics
  node, only the first identifier survives (`SemanticsConfiguration.absorb`). The other bubble has
  no parent and is still sent, on every frame of its fade.
  - the id in the message is the next free one, not a place; it is gone from the tree by the time
    you dump it
  - fix: give the tooltip its own node, `Semantics(container: true)` around it
  - the same orphan comes from a mode switch while a tooltip shows: the bubble is outside the
    mode's `ExcludeSemantics` and the offstage `IndexedStack` child, the owner's node goes and the
    bubble stays (`Tooltip.dismissAllToolTips()` on the switch clears it in the same frame), and
    from an open `RawAutocomplete` list under a field wrapped in a `Tooltip`
  - a view test calls `expectTooltipsInSemantics(t)` (`test/support/tooltip_semantics.dart`): it
    shows every tooltip and fails on an orphan overlay node
  - a bubble node has no label (the message is the owner's `tooltip` property): find orphans by
    `traversalChildIdentifier`, not by text
- Buttons inside a text field (`suffixIcon`, `prefixIcon`) that come and go with the text (a clear
  X) go inside `Semantics(container: true)`, as `ClearButton` and the commit field's buttons do.
  Otherwise the first letter gives the field a new semantics node; on Windows with accessibility
  active the bridge then sends the old node "lost accessibility focus", and the field unfocuses:
  typing keeps one letter (2026-11-23, OpenSpec change `ops-commit-field-focus`, Flutter #197193).
  - a new field like that gets a test with `expectStableFocusWhileTyping`
    (`test/support/semantics_focus.dart`), running as Windows
    (`TargetPlatformVariant.only(TargetPlatform.windows)`)
- Every message the UI shows (the notice bar, a snackbar note, an auto-status note) also lands in
  the Log mode (the user, 2026-12-10): `notices.show` does it, a snackbar goes through
  `logNote(context, text)` (`lib/ui/error_view.dart`) next to `showSnackBar`. A new message shown
  any other way gets the same. Read the Log when judging progress: the verify status file carries
  it (`log`), each case's report lists it, and an unexpected failure line there is a finding even
  when the case's checks held.
- Errors: `Session.run` returns the full error text (with Neovim's trace). Show a failed load
  with `ErrorPane` in place of the view, a failed action with `showActionError` (short snackbar,
  Details opens the selectable trace).
- File budget (OpenSpec `ops-maintainability` / TASK-269): these giants must not keep growing.
  New code for those areas goes in a sibling under `lib/ui/<mode>/` or a named helper under
  `lib/state/` / `lib/local/` / `lib/tasks/` — not more lines in the giant. Update the list when a
  split lands. Lines (`wc -l`) as of 2026-12-08, after the trim and the key catalog:
  - `lib/ui/add_ignore_view.dart` (905)
  - `lib/ui/settings_view.dart` (851)
  - `lib/local/local_backend.dart` (837)
  - `lib/ui/tasks/tasks_view.dart` (775)
  - `lib/ui/help_view.dart` (594; the keys are in `key_catalog.dart`)
  - `lib/ui/changes_view.dart` (562)
  - `lib/tasks/workspace.dart` (331, plus `workspace_*.dart`)
  - `lib/state/changes.dart` (305, plus `changes_*.dart`)
  - `lib/ui/shell.dart` (277, plus `shell_*.dart`)

## Performance

- A click changes the state at once (optimistic), then calls the backend; the refresh after it
  keeps the change or puts it back. Don't make a click wait on an RPC to redraw.
- Measure before optimizing: `UiTiming.instance` (`lib/timing/ui_timing.dart`) has `span`,
  `sync`, `time`; give a new state action a span named `<area>.<action>`. Plain tests see the
  samples in `UiTiming.instance.samples` / `summary()`.
- Proportional work: an interaction costs in proportion to what it changes on screen, not to the
  size of the app or the data. Moving a cursor moves a highlight: it does not rebuild lists, re-sort
  files, rebuild hidden modes or lay out the window. Before adding a `setState`, a
  `notifyListeners`, an animation or a derived getter, ask what it sets off downstream and keep that
  cascade to the part that changed. Four bugs of one kind (2026-11-19), all felt as lag:
  - rail width animation: an `AnimatedContainer` beside the mode area relaid every mode in the
    `IndexedStack` (hidden ones too) on every frame of the slide
  - mode switch: the shell's `setState` made new instances of all nine views, so each one rebuilt
    its whole subtree on a rail click (a few hundred ms in debug, felt like a double-click wait)
  - Add and Ignore: the `rows` getter rebuilt and sorted every file on each read, about a dozen
    reads per arrow key
  - Changes and Tasks: the same per read (`staged` / `unstaged`, `rows()`), several times per key
  - Add and Ignore pane edge: each drag event was a `setState` on the whole view, rebuilding the
    list and the preview; now only `SidePane` listens to the width (`ValueNotifier`)
- Add and Ignore in a home folder, 2026-12-02 (TASK-251; about 1,500 rows, `git status` 3 s): a
  cursor step was 115 ms p50 in `make live`
  - a move notified the whole state: about 1,690 rebuilds per step (every row on screen with its
    buttons and tooltips, the header, the filter); now `AddIgnoreState.selection` carries cursor and
    highlight, each row listens and rebuilds only when its own highlight changes (`_RowHighlight`),
    about 100 rebuilds per step (`test/add_ignore_move_cost_test.dart` gates it)
  - the list items and section counts were rebuilt per build (`rows.where` per header); now cached
    on the identity of `visible`
  - the preview loaded on every step; then after the frame, and only where the cursor rests (a
    held key showed nothing until 120 ms after it was let go; "the delay is too much", the user,
    2026-12-04). Now `PreviewState` keeps what it read (500 files / 32 MB of file bytes, checked
    against a `stat` per show, so an edit is never shown stale), the view reads 12 rows ahead and
    4 behind, a stored file draws in the step, a miss keeps the old preview dimmed and loads at
    most every 40 ms while the key is held (`test/add_ignore_preview_speed_test.dart`: 1 of 20
    held steps showed its file before, 20 of 20 after). The user prefers memory to waiting here
  - `git status` reloads overlapped (each 3 s, one per hint); the store now runs one at a time and
    folds a burst into one more run
- Changes on the same fixture, 2026-12-04 (TASK-264): a step was 288 ms p50 in the snappy test
  before any diff came, and the diff 450 ms p50 more (`changes.diff`) after a fixed 120 ms wait
  - the step: the whole view rebuilt, and `_autoWidth` measured the text of all 1,337 rows per
    build; now `ChangesState.selectedIn` (per list) and `preview` carry a step, the rows listen
    (`FileTree.selection`, which Pull request does not use yet), the width is cached on the lists'
    identity. A step builds only the new diff's lines (92 ms, mostly that)
  - the diff: an untracked file cost three git processes (`git diff`, `git status -- path`,
    `git diff --no-index`), each ~0.5 s on this machine. Now the caller passes `untracked:` and the
    local backend reads the file (`_untrackedDiff`, identical to git's output, tested); the tracked
    files of each side come in one `diffAll` per status change into `DiffCache`; a hit draws in
    the step, a miss keeps the old diff dimmed; neighbours are read ahead (`prefetchReach`)
  - the batch differs from one file's diff on renames (`-M` pairs the paths a path limit cannot):
    renames stay out of the cache, since the hunk actions use the one-file form
- Tasks list moves, 2026-11-28 (150-380 ms per `j` on `nvimos-meta` in a widget test, felt as a
  delay); three causes stacked:
  - per-read parsing: `Task.labels` / `acceptance` / `verify` and `Change.taskId` / `status` /
    `stage` re-parsed front matter and proposals (with a `RegExp` built per call) on every read,
    and `inbox()`, the label counts, `changeFor` and `branchFor` read them for every task per
    build. The sidebar's Inbox count alone was 15 ms
  - the whole view under one listener: a selection notified the browser, so the sidebar, the
    header and every row rebuilt (about 4,400 elements) to move one highlight
  - the detail panel keyed by the task's path: every move threw it away and built 950-1,180
    elements anew
- Tasks facet switches with a filter typed, 2026-11-28 (OpenSpec change
  `ops-tasks-incremental-reload`): the switch only filtered what was in memory; the time went into
  reloads around it. Every relevant git hint, and every hint without paths (focus, gitsigns, an
  index change), re-read all ~717 planning files (`tasks.load` p95 38 s), and in local mode nothing
  watched the planning folder outside the repo at all
  - the planning is read file by file from `RepoBackend.planningChanges`; a git hint refreshes
    branches and ahead counts and runs the stat check; a full load only on opening, a watcher
    `all` and `r`
  - `make timings filter=tasks` shows `tasks.load` (with `/read` and `/git`), `tasks.loadPaths`,
    `tasks.git`, `tasks.statCheck`, `tasks.go` and `tasks.query` (`/paint` each)
  - a test drives the local backend for it (`test/workspace_reload_test.dart`): the untouched
    `Task` objects stay `identical`, `tasks.load` doesn't move; the snappy test switches facets
    with a query typed and fails if that reads or parses a file
- How this project applies the general rules (_For future Flutter projects_, at the end)
  - model objects are replaced, never edited (the workspace makes a new `Task` / `Change` per
    parse), so what is parsed out of one is a `late final` field, computed once; a new derived
    field on them follows suit
  - derived lists are keyed on the identity of their input: the status store replaces `Status`
    and never edits one (`AddIgnoreState.rows`, `ChangesState.staged`); `TaskBrowser.rows()` and
    the sidebar's entries and counts (`_navCached`) have no single input, so they are dropped on
    every notice of the browser or the workspace
  - a selection is not a browser notice: `TaskBrowser.selection` is its own `ValueNotifier`; the
    rows' highlight listens to it per row (`ValueListenableBuilder`, the row content as `child`),
    the list is handed to the selection's builder as a ready `child`, and only the detail panel
    is built again
  - the detail panel has no key: the next task updates it in place, its sections are keyed by
    title, and the view scrolls it back to the top on a new selection
  - the shell hands the same mode view instances down until their inputs change (`_modeViews`)
  - the rail snaps its width and fades only its labels
  - per-item work stays trivial: `Task.number` once built a `RegExp` per call inside a sort
  - checked with a `UiTiming` span (`<area>.<action>`, `markPainted()` for the frame on screen) and
    a test that a cursor move keeps the derived data (`identical`); for the Tasks mode the snappy
    checks (Build notes) hold all of it per view

## Keys

- The shell owns app-wide keys (Alt+] / Alt+[ / Alt+1..9, Ctrl+B, `?`) and gives the keyboard
  to the shown mode on every mode switch. A mode with its own keys has a `focus` node; no
  `autofocus` in a mode, or a hidden mode in the IndexedStack takes the keys.
- Plain keys are ignored while a text field has focus (`_typing()` in the shell).
- Two-key commands (`gs`, `]f`, `zw`) go through `KeySequence` (`lib/ui/key_sequence.dart`).
  A one-key command can't be the start of a longer one: a bare `z` never fires while `zw`, `zh`,
  `zR` exist. That's why the view cycle is `Z`.
- A jump that replaces what is shown (a task link, a review, a mode switch) records where it came
  from first: `NavScope.maybeOf(context)?.push(NavPlace(label, restore))`
  (`lib/ui/nav_history.dart`). The mouse's back button pops it in the shell. A restore must not
  record again (`record: false`), or back would ping-pong.
- The rail's saved order and hidden set are mode **names**, not ids: drop names that are not in
  `Mode.values`, append modes added since the save, dedupe, and never leave `visible` empty
  (`RailState._repair`). A renamed mode starts at the end; a removed one disappears.
- Diff views (Pull request, Changes): `v` toggles Unified and Split, `Z` steps Unified → Split →
  Merge (Merge only while a merge has conflicts; `DiffPrefs.cycleLayout`).
- `Attempted to send a key down event when no keys are in keysPressed` (Alt Left, `repeat: true`)
  right after a hot restart is not an app bug. The restart clears the framework's pressed keys
  while Windows still has Alt down, so the next repeat trips a debug-only assertion in Flutter's
  raw keyboard. Leave it.
- Panes and lists: a pane is a part of a mode that takes the keys; a list is a pane that enumerates
  items (files, commits, directories, tasks). Every mode with panes follows the same motion rules:
  - Up / Down and `j` / `k` (arrows, hjkl and WASD are the same keys; a command that wanted one of those
    keys moved, and conflicts are the user's to decide). A handler never binds these letters itself:
    it asks `navKey(event)` (`lib/ui/nav_keys.dart`), so they cannot drift apart (the one exception is
    the key at D's position on QWERTY, matched by scan code: it is Right on the user's layout); a pending key
    sequence (`KeySequence.pending`, the `w` of `zw`) goes first: the previous / next item of the
    active list, in the order the list shows them (file trees: top-level files, then folders)
  - past the last item, one more Down goes to the pane visually below the list, past the first item
    Up goes to the pane visually above it; never to the diff
    (PR: head picker < FILES < COMMITS; Changes: CONFLICTS (while any) < STAGED < CHANGES < commit
    message)
  - Right / `l` goes from a list to the pane on its right (the diff); Left / `h` comes back to the
    list it came from
  - in a diff, Up / Down scroll 3 lines, Shift (or `J` / `K`) 10; `]c` / `[c` jump hunks
  - Tab / Shift+Tab visit every stop in visual order and wrap round, like a Windows or HTML page;
    the mode rail is one stop in front of the first (not each mode in it); Ctrl+arrow jumps to the
    pane in that direction; Left from a leftmost list goes to the rail
  - going up into a list from a lower pane selects its lowest visible item
  - a list keeps its selected row in view (`lib/ui/reveal.dart`); the active list's title is lit
  - the logic lives in the state class (`movePane`, `moveCursor`), not in the key handler, so a
    test can drive it; the debug bar (bug button, bottom right) shows where the focus is
  - the debug bar names the focused element by its role in the interface, not its class: a new
    `FocusNode` gets a `debugLabel` and an entry in `focusRoles` (`lib/ui/debug_bar.dart`); a
    mode with several panes under one node adds its panes to the pane tables there; it also shows
    the last key and the last mouse button or wheel event
- A new key goes into the handler and into `keyTable` in `lib/ui/key_catalog.dart` (what the Help
  mode shows). Then run `dart tool/gen_keys.dart` from the repo root: it regenerates the Keys tables in
  `plan-md/keys.md` between their fold markers (TASK-301), and `test/key_drift_test.dart` fails when
  they drift. Don't edit those tables by hand.
- A command that reads a typed character goes through `KeySequence.press` and `commandChar`, never
  `KeyEvent.character` directly: `test/character_read_scan_test.dart` fails on a direct read. The
  allowlist is `lib/ui/debug_bar.dart` and `lib/ui/branch_picker.dart` (TASK-300).

## Git and files

- Commit per feature, message `area: what changed`, the body says why; end with the trailer
  `Co-Authored-By: agent <agent@it-agent.no>`, never a Claude or Anthropic name.
- Merges into `main` use `--no-ff` (2026-12-15), so each branch stays one visible unit.
- `pubspec.lock`: a `pub get` or `flutter test` can rewrite it, and once it lost about 340 locked
  packages (2026-12-14). Before a merge or commit, restore it from HEAD (`git checkout -- pubspec.lock`);
  keep a copy in `doc-wip/` first when its change is not yours.
- A commit that belongs to a task or a proposal names it twice: a hash line in the body
  (`#TASK-230 #ops-quoted-diff-paths`), then, after a blank line, the trailers `Task: TASK-230` and
  `Proposal: ops-quoted-diff-paths` right above the Co-Authored-By line
  - only the marks that apply; a commit that belongs to neither has none
  - never a bare `#230` for a task: on GitHub that is an issue
  - a pull request description repeats the lines
- The backend repo often has the user's uncommitted work: add only your own paths, never `-a`.
- A worktree starts from the local `main`, not `origin/main`: local main has commits that are not
  pushed yet, and a worktree made from the remote would lack them. Create it from local HEAD
  (`git worktree add -b <branch> <path> main`), or set the worktree tool's base to `head`
  (`worktree.baseRef`), not the default `fresh`.
- Edit files with the Edit tool, several calls in one response when a change spans places: no script
  to write, no interpreter to start. A script (Python with `newline=''`, `sed`) only for a mechanical
  change over many files or many identical spots, where one command beats many edits. Not a habit,
  not a way around a failing shell heredoc (use Write or Edit then).
- Don't show diffs or code in the chat unless asked: this app is the review tool, the changes are read
  there. Replies are a short summary of what changed and where (file names, behavior), not hunks,
  `git diff` output or pasted code. Run `git diff` for yourself only when you need it, and don't
  quote it back.
  - The diff drawn under an Edit call is Claude Code's own display; CLAUDE.md cannot hide it, and no
    documented setting collapses it to a one-liner. Closest, unverified: `viewMode` (`focus`) in
    `~/.claude/settings.json`, `Ctrl+O` toggles the detailed transcript, `/diff` opens a diff panel.
- Python on Windows writes CRLF in text mode: open files with `newline=''` to keep LF.
- Never run `dart format` on a whole file: the code is hand-wrapped, not formatter-clean
  (`page_width: 120` notwithstanding), and one run on `pr_view.dart` reflowed ~100 untouched lines
  (2026-11-28). Write new code in the file's style by hand. Undoing such churn with
  `git checkout -- <file>` is blocked as destructive: ask the user first.
- Parallel work in forks (the user asks for threads so the main thread stays free): one worktree
  per fork beside the repo, `git worktree add -b PR-<slug> ../nvimos-ops-<slug> main`, one commit,
  no merge. Its `pub get` touches `pubspec.lock`, `windows/flutter/generated_plugin*` and adds
  `.flutter_tool_state`: never commit those from a worktree. After the merge, remove it with
  `git worktree remove --force` (only that noise is lost) and `git branch -d` the PR branch.
  - first `git status` in the worktree: any other change is work on no branch, which neither
    `git branch --no-merged` nor History's Unmerged map sees (TASK-299). Keep that worktree and
    ask; `--force` would delete it (`PR-crawl-rules` was merged with seven files of work
    uncommitted, 2026-12-09)
  Two forks that touch the same file (a test one deletes, another edits) give a modify/delete
  conflict at the merge: carry the edits into the surviving file.
- A rebase that conflicts in a generated file (`plan-md/keys.md`): take main's side, fix the source
  (`lib/ui/key_catalog.dart`), then run `dart tool/gen_keys.dart`; never merge the table by hand.
  Dart is `C:/tools/flutter/bin/cache/dart-sdk/bin/dart.exe`.
- `remote_branches_test` "fetch runs without a prompt" fails when the shell exports `GIT_SSH`
  (2026-12-19, TASK-412); unset it before a run. A test that unsets it is a follow-up.
- Away runs (`away` CLI, `tool/away/*.sh`): a builder prompt goes in as a file path, never as an
  argument ("Argument list too long" failed a whole run, 2026-12-19). The away job needs literal
  `away-resume:` and `away-remaining:` rules in the Makefile.
- Tags: lightweight, `v<yyyy-mm-dd>`, with `-HHMM` when asked for a timestamp
  (`v2026-11-28-0414`); local only unless asked to push.
- A new git query goes into both backends: `RepoBackend` (`lib/backend/repo_backend.dart`),
  `NvimBackend` calling the relay's Lua (`nvimos.git.<fn>` in `../nvimos-relay`, committed there
  on its own) and `LocalBackend` running git itself. An older relay lacks a new function: the
  caller catches and degrades (`PrState.merged` shows nothing struck through).
- Worktrees (History's Lanes and Worktrees views; `RepoBackend.worktrees`, `worktreeChanges`,
  `detachWorktree`; the relay's `nvimos.git.worktrees` and two more): a detach asks first when the
  worktree has uncommitted work (what a `pub get` leaves does not count, `worktreeWork`), the same
  rule as the worktree rule above; only a linked worktree of this repository is touched, never the
  main checkout, and nothing removes a worktree folder.
- Pushing this repo pushes `../nvimos-relay` too when it has commits for Ops (a new Lua function, a
  change the app calls): the release workflow tests against the relay's `main`, and an app whose
  relay lags degrades. Push only your own commits there; its uncommitted work stays.
- `PLAN.md` and `plan-md/` use fold markers in HTML comments (`<!-- {{{ -->`) and list items as a topic line
  with one point per line underneath. Sections marked _not strictly normative_ describe what is,
  not what must be.

## Build notes

Moved from `PLAN.md`, which describes what the app does, not how it is built.

- `make live` logs
  - everything flutter and the app print is also written to `out/live.log` (a new file per run)
  - `out/` is ignored by git
  - read its last lines when diagnosing what the running app did
  - it also has the running app's VM service URL. Read-only extensions answer over plain HTTP, e.g.
    `curl "<url>/getVM"` for the isolate id, then
    `curl "<url>/ext.flutter.debugDumpSemanticsTreeInTraversalOrder?isolateId=isolates/<n>"`
    (the semantics tree, used 2026-11-19 to find which node the accessibility errors named)
- PDF pages in the preview are an optional build (2026-11-19). pdfrx builds PDFium natively and made
  every build slow. A Dart define can't drop a pubspec dependency, so the switch is a package swap:
  - `pubspec.yaml` depends on `ops_pdf` from `packages/ops_pdf_off` (a stub: a PDF shows its facts,
    the Open button and "PDF pages are not in this build")
  - `make configure pdf=on` (`tool/configure.ps1`, 2026-11-23) writes the git-ignored
    `pubspec_overrides.yaml`, which points `ops_pdf` at `packages/ops_pdf_on` (pdfrx), and runs
    `pub get`; `pdf=off` takes the override out, `make configure` alone prints the options
  - every build option works this way: a package in an `_on` and an `_off` variant, `pubspec.yaml`
    on the default one, a line in the option table of `tool/configure.ps1`; the overrides file is
    the configuration, there is no other state
  - which builds have what (the user's rule, 2026-11-28): everyday builds and tests run fast, and
    PDF doesn't need testing all the time
    - every build and test has PDF off: `dev`, `live`, `run`, `test`, `snappy`, `snappy-app`, the
      test workflows; Markdown, HTML and AsciiDoc keep their default (on)
    - the build targets are only `dev`, `single` (also installs to `~/.local/bin`), `release`, and
      `all` (`single` then `dev`; the user asked, 2026-12-08)
      (2026-11-28: `dist`, an older `all` and `bin-local` were dropped; `build` is a hidden
      Release-folder build with whatever is configured now, not a step of `single` or `release`)
    - the exceptions have every option on (PDF, Markdown, HTML, AsciiDoc): `make single`, `make release`
      (`tool/release_steps.ps1`) and the release workflow (`.github/workflows/release.yml`, a
      configure step before its `flutter build`)
    - `single` and `release` switch PDF back off when they are done, including when a later step
      fails (the script's `finally`)
    - a new build option goes into `tool/release_steps.ps1`, the workflow's configure step and the
      table of `tool/configure.ps1`
    - the release workflow checks the PDF build before it builds (OpenSpec change
      `ops-pdf-preview`, 2026-11-28): its `pdf` job configures PDF on and runs
      `integration_test/pdf_preview_test.dart` (`flutter test -d windows`), which draws the three
      pages of `test/fixtures/sample.pdf` (written by `tool/sample_pdf.dart`); a failure means no
      release that week. It runs only before a release, not on every push
      - by hand: `make pdf-check` (PDF on, the test, PDF off again even on a failure); on GitHub
        `gh workflow run release.yml -f pdf_only=true` runs only that job, no release
  - the checkout stays on PDF off; don't switch it on for a build or a test run
  - `pubspec.yaml` points at the off stub (a fresh clone builds without PDFium)
  - while PDF is on, `pubspec.lock` shows as modified; commit the lock from the off state
  - `analysis_options.yaml` excludes `packages/ops_pdf_on` (its pdfrx import only resolves when on)
- GitHub builds the app on every push and pull request (2026-11-30): the `build` job of
  `.github/workflows/test.yml` runs `flutter build windows --release`, PDF off, so a broken native
  or release build shows on the commit that broke it, not on release day
  - on every push, not weekly: it has no `needs` and runs on its own runner beside `test`, so
    the test job takes no longer
- `build_concurrency ?= 4` in the Makefile is exported as `CMAKE_BUILD_PARALLEL_LEVEL` for the
  native build (2026-11-19; not yet checked that `flutter build windows` honours it)
- the Mac runner (no longer reachable since 2026-12-10, kept as history; don't run its targets)
  (2026-12-03, TASK-255, OpenSpec change `ops-mac-runner`): a Mac on the network
  (`ssh m1`, Apple silicon) runs checks while work goes on here; it can be reset at any time, so
  `make mac-bootstrap` sets it up from nothing (only git, curl and Xcode needed; a second run does
  nothing)
  - on the Mac: `~/tools/flutter` (the Windows version, 3.50.0) and `~/tools/nvim`; `~/ts/ops.git`
    (bare, `origin` GitHub over HTTPS, no key), its worktree `~/ts/ops` (detached at the commit
    under test: git refuses a push to a branch a worktree has checked out) and `~/ts/relay`
  - here: the remote `m1` (`m1:ts/ops.git`), and in `../nvimos-relay` a remote `m1` (`m1:ts/relay`,
    added by the first run); a run force-pushes both to `refs/heads/mac-run/<branch>`
  - `make mac-test` (the whole suite, or `files="test/a_test.dart ..."`) and `make mac-snappy`;
    `dirty=1` takes the uncommitted changes of ops and the relay too, as commits built in a scratch
    index (checkouts and indexes untouched); output printed and saved to
    `out/mac/<yyyy-mm-dd-HHMMSS>-<branch>-<what>.txt`
  - each local branch has its own place there (2026-12-03): main in `~/ts/ops` + `~/ts/relay`, any
    other in `~/ts/wt/<branch>/{ops,relay}` (worktrees made on the first run, `pub get` once), the
    relay passed as `NVIMOS_BACKEND`; one run per place at a time (a lock), places run side by side.
    `make mac-prune` removes the places and refs of branches deleted here (after a merge)
  - the scripts go to the Mac over stdin (`ssh m1 bash -s`), so the Mac runs this checkout's
    version of them; `tool/mac.ps1` drives it, `tool/mac/bootstrap.sh`, `run.sh` and `prune.sh`
    run there
  - later: a macOS build, `snappy-app` (needs a logged-in desktop on the Mac)
  - the Mac's own commands (`tool/mac/bin`: `ollama-bench`, `ollama-ctx`, `cli`, `code`) go to
    `~/.local/bin` with `make mac-bootstrap`; a file is written only when it differs
- `make mac-ollama` (2026-12-03, `tool/mac/ollama.sh`): local models and OpenCode on the Mac
  - **not this project's business**: a machine-setup side task that only lives here for now; the
    user wants it moved to a home of its own later. Don't grow it, don't tie Ops code or tests to it
  - Ollama as a boot LaunchDaemon (`com.ollama.serve`, in place of Homebrew's login agent), run as
    the account that holds the models (`ollama_user=`, default: the one it runs as now); the models,
    their context variants (`<model>-32k/-64k/-128k`, `ollama-ctx`; Ollama's 4k default is too small
    for OpenCode), the names `cli` (fastest) and `code` (best at code), OpenCode with `cli` the
    default; idempotent, needs passwordless sudo, order on a reset Mac: bootstrap, then this
  - `ssh m1 ~/.local/bin/ollama-bench`: a rough tokens per second per model, 15 s or 300 tokens
  - `ollama run` and `opencode run` over ssh with a command read stdin to its end first: give them
    `</dev/null`, or they hang
- `make mac-ngrok` (2026-12-03, `tool/mac/ngrok.sh`): ssh into the Mac from anywhere, the same
  kind of side task as `mac-ollama` (not this project's business, to move out with it)
  - an ngrok TCP endpoint to port 22 as a boot LaunchDaemon (`com.ngrok.ssh`, like sshd), config
    with the authtoken in `~/.config/ngrok/ssh.yml` (600) on the Mac; the token comes from
    `$env:NGROK_AUTHTOKEN` on the first run only, never into a repository
  - the address is temporary (new on every restart of the service): `make mac-ngrok-url`, or
    `ngrok-url` on the Mac, prints the `ssh -p <port> <user>@<host>` command
  - a TCP endpoint on ngrok's free plan needs a payment method on the account
- targets in an included `mk/*.mk` list their section with their own `help-<name>` target
  (`help-mac`, `help-snapshot`), not `help`: a second `help` target overrides the Makefile's.
  `make help` shows only each file's `help-<name>` line, under `other`; `help_format` in the
  Makefile is the list format all of them use (2026-12-09)
- `make timings` shows the UI timings (`which=totals` or `<n>` sessions back, `filter=tasks`);
  `make measure` prints the timings of Tasks clicks in a 300-task repo
- snappy checks (OpenSpec change `ops-snappy-ui-checks`), two levels on the same snapshot
  (`test/fixtures/tasks_snappy.json`, `make snapshot from=<repo>`)
  - the snapshot, as the user wants it: plain pretty-printed JSON (not gzip: git compresses and
    deltas text itself, and a refresh stays reviewable), each file's text as a list of lines, its
    mtime, the branch list; the structure verbatim (front matter, headings, checkboxes, `Status:`
    / `Milestone:` lines, fences, tables), prose lines cut to ~40 chars, the 3 longest tasks and
    2 longest proposals kept whole (`"full": true`); only what the Tasks mode reads (no
    `backlog/docs`, no `legacy/`, no unparsed notes in a change folder); about 580 KB
  - `make snappy` (also in `make test`): the widget test; widget counts and "a move rebuilds no
    sidebar" are the gate, the debug times are only printed (10x the limit fails)
  - `make snappy-app` (2026-11-28): the profile app on Windows (`flutter drive --profile`,
    `integration_test/snappy_app_test.dart`, local mode, APPDATA in a temp folder), the engine's
    frame timings per `<view>/<interaction>`; a window opens for a few minutes
  - the planning churn (TASK-266, 2026-12-04): while the Tasks part runs, `PlanningChurn`
    (`tool/planning_churn.dart`) ticks or unticks one random checkbox in a task file or an open
    change's `tasks.md` / `proposal.md` of the unpacked fixture every 200-800 ms, as an agent at
    work would (seed 266); the Tasks keys are measured under those reloads, plus
    `<view>/filtered switch` with the query `ops` typed (TASK-236's check). The driver prints and
    records `churn` (writes, files) in the run's JSON; `make snappy-app churn=0` builds it off
    (`--dart-define=SNAPPY_CHURN=0`)
    - by hand: `make planning-churn dir=<folder> seconds=60` prints one line per write; it refuses
      a folder outside `%TEMP%` (`--force` on the command line only), so the real `nvimos-meta`
      is never churned by accident: churn a temp copy
  - it records every run under **local state** `%APPDATA%/nvimos/snappy-app/` (not the repo, not
    `out/`): `<yyyy-mm-dd-HHMM>.json` plus one line per key in `history.tsv` (the trend). Same
    home as `ui-timing.json`. A long-term remote results store may come later; do not commit run
    logs. Compares with `test/fixtures/snappy_app_baseline.json` (the bar only, committed by hand):
    p90 build or raster over 16.7 ms fails, over 1.5x the baseline is drift (`strict=1` fails on it),
    judged only above 4 ms build / 8 ms raster (raster varied up to 2x between two runs with no
    code change, build within about 0.3 ms)
  - `make snappy-baseline` takes the slowest of the last 3 runs per key as the baseline; take it on
    purpose (after a speed-up, on a new machine) and commit it by hand
  - memory (2026-12-04): both levels sample the process's RSS every 250 ms and on each phase
    (`MemorySampler`, `test/support/memory_sampler.dart`; a view of Tasks, a file mode) and print
    peak and average per phase; no gate, the numbers are to get an idea
    - logged apart from the timings (`test/support/memory_log.dart`): `memory.tsv` (one line per
      run: peak, avg, the OS's max RSS, Dart heap, external, image cache) and
      `<stamp>-<run>.memory.json` (the phases) in `%APPDATA%/nvimos/snappy-app` (`make snappy-app`,
      the profile app, the real number) and `%APPDATA%/nvimos/snappy` (`make snappy`: the
      `flutter_tester` process in debug, Neovim and git not included). `make test` runs the same
      files and only prints: it sets no `SNAPPY_MEMORY_LOG`
    - the breakdown: the Dart heap (used, capacity) and external memory come over the VM service
      (`getMemoryUsage`; `make snappy` passes `--enable-vmservice`), the image cache from
      `PaintingBinding`; "the rest" is RSS less heap capacity and external: the engine, Skia/GPU,
      code. A widget test on its fake clock reads the heap only while it waits in real time, so
      most of its samples have the RSS alone
    - `tool/snappy_app.ps1` names the real record folder in `SNAPPY_RECORD_DIR`: the app and the
      driver run with APPDATA in a temp folder, and since the records moved to `%APPDATA%`
      (2026-12-03) the driver wrote them there, deleted with the folder
  - in a profile build keys have no debug names: `sendKeyEvent` needs the `physicalKey`
  - the file modes (TASK-252) have a second fixture beside the Tasks snapshot,
    `test/fixtures/files_snappy.json`: a one-off capture (2026-12-03, TASK-253) of the user's home
    folder as a file list (about 1,500 rows, mostly untracked, a few changed; about 80 tracked), with
    the real names and, where allowed, the real text (HEAD, index and working tree) of text files up
    to 64 KB; filler elsewhere. **Not a living snapshot** — do not re-run `make snapshot-files` to
    refresh it in ordinary work; leave the checked-in JSON alone unless it must be rebuilt on purpose
    - what may go in is the user's call, in a rules file outside every repository
      (`%APPDATA%/nvimos/files-fixture.rules`: `drop <path>`, `names <path>`); its names are the
      private part, so the rules never go into a repository. The tool refuses to run without it. The
      rules file is the private half of the one-off capture, not a public checklist
    - the tool also keeps the text out of any file with a secret-like string (keys, tokens, a
      password assignment, an email) and lists those files; the user decided the rest on
      2026-12-03 (categories only: personal documents and work notes dropped; AI session logs, SSH
      material, git identity names-only — never list the dropped paths in the repo or in tasks)
    - rebuild only if needed: `make snapshot-files from=<repo>` (`tool/files_fixture.dart`), then
      audit the JSON (rules honored, no secret-like text, no adult-ish words, spot-check risky path
      shapes) and let the user check it before any push. Process and audit notes: TASK-253
    - `tool/files_snappy_fixture.dart` unpacks it (tests and `make show-files`): the tracked files on
      `main`, a `feature` branch of 30 commits (every third tracked file changed, every second
      untracked path added) for Pull request, then the working tree as the rows say; paths without
      stored text get filler (`line N of <path>`)
    - `make show-files`: unpack to `out/files-snappy-repo` and `flutter run -d windows -a <repo>`
      (local mode; `-a` is dart-entrypoint-args — a bare path is mistaken for `-t`) so you can see
      the list and previews without running snappy; `unpack=1` only materializes
    - `make snappy` runs `test/snappy_files_test.dart` too: the real shell, local backend, Changes,
      Add and Ignore and Pull request (switch, `j` moves, wheel steps, a stage, Pull request's
      commits); `make snappy-app` measures the same interactions as `<mode> mode/<interaction>`
      (the word `mode`: the Tasks mode has a view named Changes, whose keys are `Changes/...`)
    - a gate the code misses on purpose is `pending` with its task (printed, not failed): a move
      rebuilds the section headers and folder rows in all three modes (TASK-251)
    - later: a long-history fixture (thousands of commits) for History and Pull request's commit list
- new backlog tasks (`nvimos-meta/backlog/tasks`)
  - before taking a number, look at what other worktrees are doing: `git worktree list` in
    `nvimos-meta` and in the frontend, the tasks folder of each, the other branches
    (`git ls-tree -r --name-only <branch> -- backlog/tasks`), and uncommitted or untracked task files
    in the main checkout
  - take the next number above the highest found anywhere, so a task made here doesn't clobber one
    a worktree is adding
  - a worktree that adds tasks reads the main checkout's numbers the same way
  - the number is in the id, the file name (`task-<n> - <slug>.md`) and the `ordinal` (`<n>000`)
  - hands-on checks go in a plain `## Verify` section ("Hands-on checks, kept apart from the build
    steps." then `- [ ]` lines), no marker comments; a feature built but not tried by the user is
    `Needs Test`, `Done` once the user says it works
- milestones are Backlog.md's own milestone files (its docs say to use its CLI; the format was read
  from its source, 2026-11-28; its `milestones:` list in `config.yml` is deprecated). Ops reads and
  creates them; the root `milestones.md` is no longer read
  - `backlog/milestones/m-<N> - <title>.md`; completed = moved to `backlog/archive/milestones/`;
    `N` is one above the highest in both folders, from `m-0`; the title in the file name is
    lowercased, whitespace to `-`, `<>:"/\|?*` removed, at most 50 chars
  - front matter `id: m-0`, `title: "..."`, `due_date: "yyyy-mm-dd"` (only when set), then
    `## Description`
  - a task stores both: `milestone: <title>` (Backlog.md's key; whether Backlog.md itself writes
    the id or the title there is not documented) and `milestone_id: m-<N>` (an Ops key Backlog.md
    doesn't know and its CLI may drop); the id wins when they disagree, the next Ops edit writes
    the current title; reading never rewrites a file
  - a proposal without a task: `Milestone: <title>` and `Milestone-Id: m-<N>` under `Status:` (or
    as their own paragraph under the title); a proposal with a task follows the task
- Flutter on exFAT (`H:`): if builds fail on symlinks or file locks, move the SDK to an NTFS drive.

### Build order (one commit each)

1. `flutter create --platforms=windows`, app shell with the sidebar and an empty main area.
2. RPC client with tests against a headless `nvim --listen`.
3. Backend wrapper: attach, events, seq checks, resync.
4. Connection screen: address field, connect, retry, status bar with the live cursor.
5. Pull request view: branch pickers, commit list, file tree.
6. Unified diff view.
7. Click to show in Neovim (`show` / `open`).
8. Live refresh from git hints and buffer events.
9. Changes view: file stage/unstage/discard.
10. Hunk stage/unstage/discard.
11. Commit.
12. Tasks: parsers with unit tests.
13. Tasks: repo loading and the list + detail panel (read-only), Linear-style shell.
14. Tasks: status, priority and checkbox edits; keyboard.
15. Tasks: inbox with "Needs attention".
16. Tasks: branch link and Review tie-in with the Pull request view.
17. Tasks: archive into spec, spec browser with "changes that touched this".
18. Tasks: legacy viewer with Promote to task; milestones.
19. README: how to run (`nvim --listen 127.0.0.1:6666`, `flutter run -d windows`).

## For future Flutter projects

Learnings meant to carry over to other Flutter apps; nothing here depends on this project. Each
says the rule, why, and the trap it came from.

### Responsiveness: proportional work

- The principle: an interaction costs in proportion to what it changes on screen, not to the size of
  the app or the data behind it. Moving a cursor moves a highlight; it does not rebuild lists,
  re-sort data, rebuild what is hidden or lay out the window. Lag in a desktop app is almost always
  a cascade: one small change that, through rebuilds, notifiers and getters, makes work
  proportional to everything.
- Before adding a `setState`, a `notifyListeners`, an animation or a derived getter, trace what it
  sets off downstream: which widgets rebuild, what they read, what that recomputes. Keep the
  cascade to the part that changed.
- Know the three trees: widgets are cheap, short-lived descriptions; elements and `State` persist;
  render objects lay out and paint. "Rebuild" means running `build` methods and reconciling, not
  recreating state. It is CPU on the UI thread, several times dearer in debug builds.
- Widgets compare by identity: a new instance at the same place counts as changed, even with the
  same fields, and Flutter rebuilds its whole subtree. The identical instance (cached or `const`) is
  skipped at once.
  - so a parent's `setState` should not hand fresh instances to expensive children; keep them
    while their inputs are the same, and let each subtree rebuild from its own listeners
  - watch for this above `IndexedStack`, tab views and anything that keeps hidden pages alive: they
    rebuild and lay out what nobody sees
- Derived data is computed once per change of its inputs, not once per read.
  - a getter that filters or sorts looks cheap at the call site and gets read many times per frame
    (the handler, the build, scroll-into-view, side panes); cache it
  - key the cache on the identity of an immutable input (a store that replaces its snapshot object
    instead of editing it makes this trivial and safe); without one, drop the cache on every notice
    that can change it, and let a notice that only moves the cursor or selection keep it
  - a test pins it: after a cursor move the derived list is `identical` to the one before
- A state that re-queries the backend on a git hint asks a `ShownGate` (`lib/state/shown_gate.dart`,
  fed by `Session.shownMode`) first: hidden, it only marks itself stale and refreshes once when its
  mode is shown (TASK-192). A new such state does the same; test: a hint while hidden makes no call.
- Notifiers: a cursor move and a data change are different notices. Listeners that recompute data
  should not run on cursor moves; separate the notifiers or mark the notice.
- `ListenableBuilder` / `ValueListenableBuilder`: listen to the narrowest listenable, wrap the
  smallest subtree that shows it.
- Animate paint, not layout.
  - an animated size (`AnimatedContainer` width, `AnimatedSize`) relays its neighbours every frame;
    next to a large subtree that is a full layout per frame and the animation crawls
  - snap the size, animate only opacity, colour or a transform, inside a `RepaintBoundary`; a
    sidebar toggle reads as snappy when it is instant
- Per-item work in loops over hundreds of items stays trivial: a `RegExp` built per call, or a
  re-parse inside a sort comparator, costs whole frames.
- Drag to resize (a pane edge, a splitter): the edge stays exactly under the pointer, as if grabbed.
  - anchor the drag: on drag start keep the size and the pointer's global x; on each update set
    size = start size ± (pointer x − start x). Don't add `details.delta` to the size the last
    build showed
  - why: several pointer events arrive between two frames; each one added to the same stale size,
    so all but the last delta of a frame were lost and the edge trailed the mouse like a lever
    (Add and Ignore's side pane, 2026-11-19, `lib/ui/side_pane.dart`)
  - start the drag at pointer down (`dragStartBehavior: DragStartBehavior.down`) so the slop is
    not swallowed; clamp only what is shown, not the anchor, so the edge picks the pointer up again
    after it went past a limit
  - the size goes through a narrow listenable (`ValueNotifier`) that only the pane listens to; the
    neighbours are relaid, never rebuilt
  - a test sends several moves without a pump between them and expects the size to change by
    exactly their sum
- A window resize changes a dimension, not the content: cache the content by what it actually
  depends on (a column count, a search query, a list of rows) and hand Flutter the same widget
  instances, so a width change is layout only.
  - Help rebuilt every key column, table and highlighted span on each width change (80-220 ms per
    frame in a widget test). The split and columns are cached by column count and query; a single
    width change reflows at once, a drag (a second change within 150 ms) freezes the table once
    with one-line rows, scales it uniformly per frame, and reflows 150 ms after the last width
    change (`lib/ui/help_view.dart`, 2026-11-20)
  - hidden pages kept alive are laid out on every resize (`IndexedStack` lays out all its
    children): in Ops, nine modes were ~90 % of a resize (4,500 layout calls, 100-160 ms per width
    change in a debug widget test; the shown mode alone 17-40 ms). Skipping hidden children
    outright (`KeepAliveStack`, 2026-11-20, reverted) left them dirty or never laid out: the
    semantics pass asserted (`!semantics.parentDataDirty`, `!childSemantics.renderObject._needsLayout`)
    and code reading a hidden render box's size failed `hasSize`. What works (`lib/ui/shown_stack.dart`,
    2026-12-04, TASK-198): lay every child out once, with `parentUsesSize: false` so each is its own
    relayout boundary; on later layouts the shown child gets the new size and a hidden one is laid
    out at the constraints it kept (`child.layout(child.constraints)`, a no-op unless it changed
    itself). A hidden subtree that changes lays itself out at its old size, so nothing stays dirty;
    paint, hit tests, semantics, focus and finders see only the shown child
    (`test/shown_stack_test.dart`; `test/shell_resize_test.dart` fails if a naive skip comes back)
  - the Help table keeps at least 250 px per column and clips the right edge below that
- The window is at least 468 px wide (rail 180 + divider + the narrowest pane 280 + its 7 px
  edge), enforced by `WM_GETMINMAXINFO` in `windows/runner/win32_window.cpp`; without it a 280 px
  pane plus the rail overflows.
- Measure: a stopwatch from the input event to the next painted frame
  (`addPostFrameCallback` after `scheduleFrame`), recorded per interaction, says where the time
  goes. "It waits for a double click" was a rebuild of every page; the measurement tells them apart.
- Profile when the stopwatch says "slow" but not why: a CPU profile from inside a widget test.
  - run `flutter test --enable-vmservice <file>`; in the test, `Service.getInfo()`
    (`dart:developer`) gives the VM service URI, `vmServiceConnectUri` (package `vm_service`,
    import `dart:isolate` with a prefix: `Isolate` clashes) connects
  - take `getVMTimelineMicros()` before and after ~30 interactions, then
    `getCpuSamples(isolateId, start, end - start)`; count each function once per sample
    (inclusive) and keep only frames whose `resolvedUrl` is the app's own `lib/`: framework frames
    hide the app's share
  - the app's getters showing up at all (`Task.labels`, `FrontMatter.list`, `inbox`) points at
    per-read work; mostly `Element.mount` / `inflateWidget` points at a subtree remounted per
    interaction (a key that changes, a fresh instance); mostly `updateChild` at a rebuild too wide
  - count what rebuilds with `debugOnRebuildDirtyWidget` (per widget type, one interaction): the
    deterministic check a test can gate on, where times on a busy machine vary 2-3x
  - drop the profiler from the committed test (`vm_service` is only a transitive dependency)
- Model objects that are replaced, never edited, can compute what they derive once (`late final`);
  a getter that parses on every read looks free at the call site and costs a frame once a sidebar
  count or a filter calls it for every item.
- A selection is a narrower notice than a data change: give it its own `ValueNotifier`, let each
  row's highlight listen (the row content as the builder's `child`), and pass the list itself as a
  ready `child` to whatever rebuilds on the selection. A detail panel keyed by its item remounts on
  every move; leave the key off, key its sections, and reset its scroll explicitly.
