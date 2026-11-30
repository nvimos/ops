# Phase 1 without hands: the visual pass

Phase 1 of `working WIP continue.md` is the manual test pass, deferred to December. This is the
cheap answer to "can a machine walk some of it": a widget test that opens the **real window** over a
throwaway repository, presses the real keys and clicks with the real mouse, checks what the screen
says, and saves a PNG of every step. `make shots`, 42 seconds, nothing built, no window on the
desktop, no user.

```
make shots     # flutter test tool/visual_pass_test.dart --timeout 180s
```

The PNGs and the list of what each one is for land in `out/visual/` (`shots.md` there mirrors
section 3 below). `out/` is already gitignored.

## 1. Why this shape

| other way | cost |
|---|---|
| a real build + Windows screenshots | a 1-2 minute build, a window that steals focus, screen coordinates, `PrintWindow` or `CopyFromScreen`, ~30 s per run, breaks when the user clicks |
| golden tests | every font or pixel change goes red; we want evidence, not a pixel contract |
| this | `flutter test`, one file, ~45 s, no build, no window, no screen |

What makes it real rather than a mock: the app is the app. `Session.openFolder` connects the
**local backend** (`lib/local`), the same one the window uses when you open a folder without
Neovim, so git is real and no sockets, Neovim or relay plugin are involved. The window is
`SessionScope(session: s, child: MaterialApp(theme: buildTheme(), home: const Shell()))`, the same
tree `test/widgets_test.dart` and `test/shell_dispose_test.dart` pump. Keys go through the shell's
own handlers (Alt+N, Enter, `t`, `c`, `j`, `k`), clicks through the real widgets.

The catch, and why it is a *visual* pass: `flutter test` paints with its own square-glyph font. The
harness loads Segoe UI, Consolas and MaterialIcons from disk (`setUpAll`) so the theme's text and
the icons read like the app. Texts whose style carries **no** family — tooltip bubbles, some
`TextButton` labels (`SmallButton` sets `textStyle: TextStyle(fontSize: 12.5)`), a few marks in the
diff — still come out as light blocks; on Windows those use the system font and look right. Read
those shots by their neighbours; the assertions are what actually check them.

Not a golden test: nothing is compared against a stored image, so a font or colour change cannot
turn the run red. The checks are ordinary widget expectations; the PNGs are the evidence a person
would otherwise have gone looking for.

## 2. How it runs (the traps worth knowing)

- The first frame is built inside `tester.runAsync`: the modes start git work as the window
  appears, and a `Process` started on the test's own clock leaves a timer pending at the end
  ("A Timer is still pending even after the widget tree was disposed").
- A step waits **both** clocks: `runAsync(delay)` for the backend's real work, then
  `pump(delay)` so the test's fake clock moves too. Without the second one, anything that
  debounces (the History detail waits for the cursor to rest) never fires.
- Alt+N switches the mode and puts the keyboard on the **rail** (by design, so the arrows walk it).
  Enter then goes into the mode, and a mode only loads what it shows once it has the keyboard.
- Screenshots are a `RepaintBoundary` around the whole `MaterialApp`, captured with
  `RenderRepaintBoundary.toImage` inside `runAsync`.

## 3. What it checks

The running total: **6 tests, 19 shots, 42 s**, all green on `main` (e9d17bd).

### Group 1 - History graph (TASK-234)

| Phase 1 item | check | shot |
|---|---|---|
| 7-day range | a first visit opens at "7 days" | `05-history-graph` |
| widen the range | `t` steps to "30 days" and the graph reloads | `06-history-30-days` |
| grouped stacks | `c` groups: "stack: PR-invoices -> PR-totals, 2 commits", one heading per stack | `07-history-grouped` |
| merge row | visible in the graph, with its two lanes | `05-history-graph` |
| commit detail + diff | a row clicked: message, parents, files changed, the file's diff | `08-history-commit` |
| columns menu, filters, draggable divider, `y` copy | **not covered** (menu and clipboard; see section 4) | |

### Group 2 - incremental reload (TASK-236)

| Phase 1 item | check | shot |
|---|---|---|
| a facet switch with a filter typed | "cart" typed, then Needs Test: the field still reads "cart" and the list changes | `18-tasks-filter-facet` |
| a change made outside the app | `notes/extra.md` written from the test shows up as an untracked row, no reload | `10-changes-watch` |
| `r` reloads | **not covered** | |
| a watcher event without a full read | **not covered** - needs counters inside the app, not a screen | |

### Group 3 - merging (143-147, 150-153)

| Phase 1 item | check | shot |
|---|---|---|
| two revisions reviewed (the state a merge starts from) | base main / head PR-totals: 2 commits, 2 files, the diff | `02-pull-request-diff` |
| the merge dialogs themselves | **not covered** (would need two branches merging in the fixture and a click on Merge) | |

### Group 4 - the older Needs Test batch

| Phase 1 item | check | shot |
|---|---|---|
| rail order, mouse (TASK-200) | a rail icon dragged with the mouse lands elsewhere | `03-rail-mouse` |
| rail order, touch (TASK-200) | the same drag as a touch pointer | `04-rail-touch` |
| Add and Ignore on a repo with many files (TASK-208) | Staged / Changed / Untracked with their rows and actions | `11-add-ignore` |
| "all files" toggle | **not covered** | |
| ignore pane, dead rules (TASK-193 3.8) | the project `.gitignore` with `!out/keep.txt` and the repeated `*.log` struck through; a nested file with `!generated/keep.md` struck through | `12-ignore-pane`, `13-ignore-pane-nested` |
| ignore pane resize | **not covered** | |
| milestone on a task (TASK-226) | the detail panel's Milestone row, `m-1` | `16-task-detail` |
| assigning a milestone from the menu | **not covered** | |
| Purrage 1-5 (look) | **not covered** - a matter of taste, not of assertions | |
| the app icon in a release build | not here: the `GCL_HICON` method settled TASK-201 already | |

### Group 5 - feel

| Phase 1 item | check | shot |
|---|---|---|
| `j`/`k` through Open tasks, from a click (TASK-225) | a row clicked, `j` to the next task with its detail, `k` back | `15-open-tasks`, `17-tasks-jk` |
| tooltips, no `Failed to update ui::AXTree` (TASK-199 4.2) | a tooltip bubble on a hovered row icon; `expectTooltipsInSemantics` walks every tooltip on the screen and finds no orphan bubble (the thing that warning is about) | `19-tooltip` |
| the warning itself in a `make live` run | **not covered** - it is a log of the real app's accessibility bridge | |

## 4. What it can't do, and what stays cheap

- **The window around the app**: title bar, taskbar, Alt+Tab, the exe's icon. Those are the OS's,
  not Flutter's. The cheap method that works is already in the repo's history: launch the built exe,
  read its window's `GCL_HICON` with `GetClassLongPtr` and save it as a PNG (TASK-201). For the rest
  of the frame, `make shots-live` (section 5) prints the real window, title bar included.
- **Neovim in the loop**: the harness uses the local backend. A real Neovim edit is the same
  watcher event as `File.writeAsString`, which `10-changes-watch` already covers.
- **Things a screen does not show**: "a watcher event without a full read", the `AXTree` warning,
  how it *feels*. For these the honest answer stays a `make live` run by the user.
- **Menus and clipboard**: the columns menu, "all files", the milestone menu, `y` copy are each a
  menu open plus an assertion; 10-20 lines each, worth adding the next time one of them changes.

## 5. The print-true twin: `make shots-live`

The pass above is fast and hands-off but paints with `flutter test`'s engine, so it cannot show the
window's title bar, the taskbar icon, or what a text with no font family really looks like. When
that is the question, there is a second, smaller tool with the same output folder:

```
make dev                     # once, so build\windows\x64\runner\Debug\ops.exe exists
make shots-live              # the opening window as out/visual/live-00-open.png
make shots-live modes=1,5    # also walk Pull request, then History, with Alt+<n> then Enter
```

`tool/shots_live.ps1` starts the exe, waits for its `MainWindowHandle`, and captures it with
`PrintWindow(hwnd, hdc, PW_RENDERFULLCONTENT)`, so the shot includes the title bar, the frame and
the real fonts. It then closes the window it opened. Costs a `make dev` and a few seconds in the
Debug build; no screen-scraping, no coordinates, no focus needed to *capture*.

The caveats are the reason this is the twin and not the main tool:

- The window **does** appear for a moment and **does** take the keyboard while the mode walk runs
  (Alt down, digit, Alt up, Enter). So it is not for a run you want to keep typing in. Without
  `modes=` it only opens, shoots and closes.
- From a background shell the key walk often does not reach the app: both shots come out identical.
  The script notices (same size, so it prints a warning instead of pretending) and you can re-run
  it with the window in front. The capture is reliable; the driving is the fragile half.
- One shot per mode, no assertions. It answers "how does it look", not "is it right" - that is the
  widget pass's job.

| question | tool |
|---|---|
| did this step behave, and what did it look like | `make shots` (asserts, 19 shots, ~42 s) |
| what does the real window/exe look like (title, icon, fonts) | `make shots-live` |

## 6. What it already found

- The task detail's Milestone row shows the **id** (`m-1`) where the task's file says
  `milestone: v1 launch`. Either that is intended ("the id is stable across a rename") or the row
  should read the name; the shot makes it obvious either way (`16-task-detail`).
- Add and Ignore opens with the ignore pane already showing (the tab "Ignore rules" chosen), so `p`
  hides it rather than showing it. Fine, but it means the Phase 1 note "press `p` for the panes" is
  wrong on a fresh window.
- Alt+N leaves the keyboard on the rail. Walking a mode with `j`/`k` after Alt+N does nothing until
  Enter (or a click) goes in. That is the design (arrows walk the rail), but it is the sort of thing
  a manual pass would have stumbled on first.

## 7. Where it lives

```
tool/visual_pass_test.dart   the pass: the fixture repo, the steps, the checks, the PNGs
tool/shots_live.ps1          the twin: launch the built exe, PrintWindow it to a PNG
Makefile                     make shots, make shots-live [modes=]
out/visual/*.png             the shots of the last run (gitignored)
out/visual/shots.md          written by the run: each shot and the Phase 1 item it stands for
```

The file is outside `test/` on purpose: `flutter test` with no arguments would otherwise pick it up
and write PNGs into every `make test`. It imports `test/support/tooltip_semantics.dart` for the
tooltip check.
