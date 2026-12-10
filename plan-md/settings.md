<!-- vim: set nowrap fdm=marker: -->

# Plan: Settings mode

Part of [PLAN.md](../PLAN.md). This file owns every setting, its default and where it is saved.

#### Settings mode

<!-- {{{ -->
- what Purrage's Settings had, plus what this app added; every choice is saved at once in
  `%APPDATA%/nvimos/state.json` and applies without a restart, since it is read where it is used
- the page is three tabs, and the open one is remembered (`settingsTab`; unknown or unset: Opening)
  - Opening: EDITOR, TERMINAL, FOLDERS, CRAWL
  - Files: DELETE, CONFIRM, PREVIEW
  - Window: WHEEL, TOOLTIPS, MODES
  - a tab switch neither saves nor drops what is typed: the editor command stays in its field, and a
    refused wheel step stays with its error
  - the tab row is one focus stop, above the page; a click on a tab focuses it too
- EDITOR: the editors found on this machine in detection order
  - a click on a row makes that editor the command (the row in use stays unclickable, as clicking it
    would change nothing); a saved command leads, marked as the one in use
  - the field takes a command with `{file}` and `{line}`; Save keeps it, "Use the detected one"
    clears it so the first detected editor leads again
  - Test opens `PLAN.md` — the open repository's, else the app's — in the editor in use, and a
    failure shows as the usual action notice
  - the header's refresh looks for editors and terminals again
  - Notepad is the last resort on Windows only; on macOS and Linux nothing found makes an open
    say "No editor is set. Pick one in Settings." instead of failing on a missing `notepad`
- TERMINAL: the terminal a repository's menu starts; the first found until one is picked
- FOLDERS: what a folder opens in, in Repos and in Add and Ignore alike: the system's opener
  (default: Explorer on Windows, `open` on macOS, `xdg-open` on Linux) or the editor
- DELETE: `To the trash` (default) or `For good` — what the Delete action of Add and Ignore does
- CONFIRM: `Ask first` or `At once` (default, as in Purrage); the question names what goes and
  follows the trash choice
- finding programs: one finder for every program Ops looks for (`lib/local/tool_finder.dart`):
  `PATH` first (a real `.exe` before a `.bat`/`.cmd`, never the working folder), then the
  program's install places, walked one folder level deep (no deep crawl), then Everything's
  index (`es.exe -n 20 wfn:<name>.exe`, on `PATH` or `%ProgramFiles%\Everything`, 3 s at most,
  only while Everything runs); kept for the session
  - WinGet's places come first: `%LOCALAPPDATA%\Microsoft\WinGet\Links`, then
    `WinGet\Packages\<name>*`, one stat each
  - editors and terminals: their names on `PATH`; nvim-qt also `%ProgramFiles%\neovim-qt*\bin`
  - Meld: WinGet links, `%LOCALAPPDATA%\Programs\Meld*`, `%ProgramFiles%\Meld*`,
    `%ProgramFiles(x86)%\Meld*`
  - Mergiraf: WinGet links and `WinGet\Packages\mergiraf*`, `~\.cargo\bin`, scoop shims
- MERGE TOOLS (Git tab): where Meld and Mergiraf were found, read-only and selectable, or "not
  found" with the places searched; Look again searches anew (OpenSpec change `ops-merge-view`)
- MERGE WORKTREES (Git tab): where a merge with conflicts waits while it is resolved and tested,
  local mode, for the next merge (`mergeWorktrees`)
  - In the temp folder (default): `%TEMP%\nvimos-ops\<repo>\merge-<branch>`
  - Beside the checkout: `<repo>-merge-<branch>` next to the main checkout
  - see `pull-request.md` (the merge steps, OpenSpec change `ops-merge-finish-split`)
- WHEEL: rows one Shift + wheel notch moves a list
  - 2 to 1000, 5 until chosen; a number out of the range is said under the field and not saved
- TOOLTIPS: the mouse pointer's size, which places every tooltip (`lib/ui/pointer_tooltip.dart`,
  TASK-210, the user's rule of 2026-12-04)
  - a tooltip sits just above the pointer's tip, centred on it across, with a gap of half the
    pointer's size, at most 8 px; near the top edge, where it does not fit, below the whole pointer
    (its full size, then the gap); always inside the window
  - every `Tooltip` passes `positionDelegate: pointerTooltipPosition` (a test fails on one that
    doesn't); the mouse position comes from a global pointer route. With no mouse over the control
    (keyboard focus) and in Flutter's own tooltips (an `IconButton`): the theme's place, 24 px
    above the control's centre (`preferBelow: false`)
  - Automatic (default): Windows `HKCU\Control Panel\Cursors\CursorBaseSize` over the method channel
    `nvimos/pointer`, re-read on `WM_SETTINGCHANGE`; `Software\Microsoft\Accessibility\CursorSize`
    (1–15, 16 × (n + 1) px) is the fallback. Windows draws the pointer at that size times the display
    scale, so it is the size in logical px as it is (until 2026-12-04 it was divided by the scale:
    80 px read as 64 at 125 %). Off Windows, 32. The row shows what it found ("pointer 80 px")
  - a fixed number (0 to 500 logical px) is the pointer size instead, until Automatic is chosen again
    (a number saved before 2026-12-04 was a distance below the control; it now reads as the size)
- PREVIEW: whether the Add and Ignore preview draws a PDF's first pages (off: a note and an Open
  button)
  - PDF pages are drawn only in the release builds (`make single`, `make release`, the release
    workflow); everyday builds show the note
  - a release is built only after a CI check draws the pages of a sample PDF in the PDF build
    (OpenSpec change `ops-pdf-preview`)
  - `make release` and the weekly workflow publish a **prerelease**; `make promote tag=` or the
    Promote workflow turns a tried prerelease into Latest (OpenSpec change `ops-release-promote`)
    - the weekly run is Wednesday 18:15 UTC; a run releases unless today's UTC version tag already
      exists, so a manual run the same day as the last release is fine (no minimum age)
    - a triage run publishes its prerelease after the tests and builds of the same run, once a
      reviewer approves it in the run (the production environment); it needs the PDF check and at
      least one passed build, and never publishes a commit the branch has moved past
- CRAWL: how many levels below its start folder the crawl looks for repositories, 1 to 12 (default 7,
  see Repos); it applies to the next crawl
- CRAWL LIMIT: how many folders one crawl opens before it stops, 1,000 to 1,000,000 (default 20,000); the
  message of a stopped crawl points here; it applies to the next crawl
- MODES: the modes hidden from the rail, in rail order; a click on a row puts that mode back in the
  place it was dragged to. The rail's order itself is changed by dragging its icons (see the rail)
  - **Track the rail arrangement for this project separately**: a checkbox (the text is part of its
    tap target, the pointer, a tooltip) above Reset the rail; ticked, this project keeps its own
    order and hidden modes (see the rail); disabled without a project
  - **Reset the rail** restores the default order and shows every mode, in the arrangement shown (the
    project's own while ticked)
<!-- }}} -->
