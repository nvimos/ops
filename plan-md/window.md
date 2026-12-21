<!-- vim: set nowrap fdm=marker: -->

# Plan: Window, rail and bars

Part of [PLAN.md](../PLAN.md). This file owns the window layout, search fields, lists, the start (Connect to Neovim) screen, the mode rail, the debug bar, the status bar.

## The UI

Description of the UI.

### Layout of the window

_not strictly normative_

<!-- {{{ layout -->
The window is one column: the mode area (everything above the bars), the debug bar when it is
on, and the status bar. The debug bar is a pane, not an overlay: it takes its height from the
mode area, which shrinks upward.

```
┌────┬───────────────────────────────────────────────────────────────┐
│    │ Mode area                                                     │
│    │ ┌───────────────┬──────────────────────────────┬────────────┐ │
│ R  │ │ Left pane     │ Main pane                    │ Review     │ │
│ a  │ │               │                              │ panel      │ │
│ i  │ │ Revision      │ Diff                         │ (only when │ │
│ l  │ │ pickers       │                              │ reviewing) │ │
│    │ │               │                              │            │ │
│    │ │ Files         │                              │            │ │
│    │ │               │                              │            │ │
│    │ │ Commits       │                              │            │ │
│    │ └───────────────┴──────────────────────────────┴────────────┘ │
├────┴───────────────────────────────────────────────────────────────┤
│ Debug bar (when on)                                                │
├────────────────────────────────────────────────────────────────────┤
│ Status bar                                              [bug]      │
└────────────────────────────────────────────────────────────────────┘
```

- the rail is as high as the mode area; the two bars span the whole width
- the window is at least 468 px wide (rail expanded 180 + divider + the narrowest pane 280 + its
  7 px edge), so the 280 px panes never overflow; `windows/runner/win32_window.cpp`
  (`WM_GETMINMAXINFO`)
- Pull request and Changes have the left pane (resizable), the main pane and, while reviewing, the
  review panel; Changes' left pane holds Staged, Changed and the commit message instead
- Tasks, Repos and Help fill the mode area with one pane
- the bug button at the right end of the status bar shows and hides the debug bar
- in a debug build, Inspect beside the bug button toggles Flutter's widget select mode
- the status bar shows the backend in front of the connection dot
  - a little desktop for the local backend, Neovim's mark for Neovim; faint while not connected
  - the tooltip reads "Backend is local" or "Backend is nvim"
<!-- }}} -->

- Search and filter fields (Tasks, Repos, branch pickers, command palette, Help) have an x at
  the right edge while they hold text; a click clears the field (`ClearButton` in `ui/widgets.dart`)
  - Alt+X in such a field does the same, and refreshes what it filters, so the filtering resets
  - Left in a filter moves the text cursor; at the leftmost edge, or in an empty field, it goes to
    the pane on the left (the mode rail; in Tasks the Facets)
  - the query syntax is the same in every filter (Tasks, Repos, Add and Ignore, History, Settings,
    Browse, the branch picker): plain text and phrases, `{407..413}` and `{a,b}` braces, `[..]`
    regex (or `/.../`), `*` and `?` globs, `OR` / `AND` / `NOT` with parentheses
    - a path (`/a/b`, `c:/a`, `a\b\c`) matches as written, never as a pattern
    - a pattern that does not compile falls back to plain text; it never throws

- Lists keep the selected row in view
  - how: the row's real position is read from the render tree (`revealIndex` in `ui/reveal.dart`);
    a row that is not built yet is reached by the average height of the rows that are, frame by
    frame, until it exists
  - no row height is written down anywhere, because heights change with the font size, which is
    meant to become a setting; the folder rows (25 px) and file rows (29 px) of today are not used
  - found by a bug: an assumed 24 / 26 px per row left the last file, in a folder at the end of
    the list, below the pane

- Initial view (Connect to Neovim)
  <!-- {{{ initial view -->
  - shown in place of the current mode whenever the app is not connected, at startup and after Neovim goes away
  - the same screen shows in the Repos mode over an open session (Esc, see "Repos mode")
  - it works from the keyboard (see Keys, "Start screen"): the Recent list takes the keyboard when
    the screen appears; with no entry, and nothing behind the screen, the app keeps the keyboard
    (Tab goes to the rail)
  - the mode rail on the left and the status bar stay visible
  - the local backend is the default (2026-11-19): with no argument and no `NVIMOS_ADDR`, the app
    opens the last folder it opened locally that still exists, else the working directory, without
    Neovim; it never starts a Neovim on its own
  - an address as the first argument, or `NVIMOS_ADDR`, connects to that Neovim instead
  - an existing directory as the first argument opens that folder locally; the project then opens
    in the first mode with something to do, as clicking the Active Directory once more does in Repos
  - a folder that is not a repository ends here, with the error, the recents and the address field
  - an address field with a Retry button; Enter in the field also connects
  - a new address drops the current connection and connects there
  - while connecting (or while a Neovim start waits to connect) the button reads "Cancel";
    it ends the attempt at once and shows "connecting cancelled"; the start buttons work again
  - an attempt gives up after 8 s with "no answer from <address> within 8 s" (a listener that
    accepts but never answers: a hung Neovim, another program); its socket is closed
  - a failed attempt shows a short reason under the field:
    "no Neovim listening on <address>", "the nvimos plugin is not loaded in this Neovim"
    or a backend API version mismatch
  - after a failure or a lost connection the app does not retry by itself; Retry tries once more
  - buttons that start Neovim, then connect
    - Start Neovim: `nvim` in its own console window
    - Start nvim-qt: the GUI, with `-platform windows:darkmode=1` and the config's
      `%LOCALAPPDATA%\nvim\nvim-qt.qss` as `-stylesheet` when it exists; nvim gets the rest after `--`
    - Start headless: `nvim --headless`, detached from the app: no window, no terminal,
      keeps running after the app quits
    - each listens on the address, with the backend plugin loaded after the config, like `make nvim`
    - the plugin checkout is `NVIMOS_BACKEND`, else an `nvimos-relay`, `relay` or
      `nvimos-poc-backend` folder holding `plugin/nvimos.lua`, right in the exe's folder or in `~/ws`
      - the working folder, the opened folder and parent folders are never searched
      - a checkout inside the repository being opened is refused with a notice (so is a relative
        `NVIMOS_BACKEND`); with no folder named, the repository around the working folder refuses a
        found checkout, not `NVIMOS_BACKEND`
      - the Log names the plugin file that is loaded
      - the same holds for a new Neovim from Directories: the connected Neovim's plugin is refused
        when it lies in the picked repository
    - the pressed button reads "Starting…" while the app waits up to 12 s for it to listen
      (3 s per connect attempt); then "Neovim did not listen on <address> within 12 s"
    - when something already accepts connections on the address, nothing is started and the
      field says "<address> is taken by a program that does not answer as Neovim with the
      nvimos plugin; close it or use another address"
    - every failure on this path (a launcher exception included) ends as text under the field,
      and the buttons never stay disabled for good
    - "nvim is not on PATH" (or nvim-qt) or a missing plugin checkout show under the field
    - a program started or detected by name (Neovim, nvim-qt, editors, terminals) is taken from the
      absolute folders of `PATH` only, never from the working or opened folder
  - a Stop headless button stops every `nvim.exe --headless` of this user, found in the process list
    - "stopped <n> headless Neovim" or "no headless Neovim running" shows under the field
  - a lost connection shows "Neovim went away" and returns to this view
  - a box with the ways to start the backend, selectable for copying:
    `nvim --listen 127.0.0.1:6666`, `:NvimosServe` in a running Neovim,
    `make nvim` in this repo, and `ssh -L …` for the supported remote path
  - a non-loopback address shows the badge `remote, unencrypted`, explains that anyone on the
    path can read and change the session, and is not saved in Recent; the status bar keeps the
    badge for the session (SECURITY.md)
  - once connected, the app subscribes to buffers, windows, git and jobs,
    and the selected mode replaces this view.
  <!-- }}} -->

### Left sidebar (mode rail)

<!-- {{{ sidebar -->
- a narrow strip, 48 px wide, on the left edge of the window
- the top item is a toggle that expands and collapses the sidebar
  - expanded, each icon gets a short label beside it, so the sidebar stays narrow
  - hovering an icon or label shows a brief explanation of the mode,
    like an HTML `title` tooltip.
- one icon per mode, top to bottom (Alt+1 … Alt+9): Pull request, Changes, Add and Ignore, History, Tasks, Repos, Settings, Log, Help
  - the order is the user's: drag an icon up or down the rail; it is saved in the state file and the
    next start uses it
  - a press becomes a drag only after the pointer moved 8 px (a finger: Flutter's touch slop,
    18 px); a shorter wobble stays a click that opens the mode
  - right-click an icon to hide that mode; it leaves the rail, and Alt+1..9, Alt+[ / Alt+] and the
    wheel skip it
  - at least one mode stays visible; Settings lists the hidden modes and puts one back in the place
    it was dragged to; a **Reset the rail** button restores the default order and shows them all
  - the saved arrangement is names, not ids: at startup a name that no longer exists (a mode was
    renamed or removed) is dropped, a mode added since the save comes last, duplicates go, and a
    hidden set that would hide every mode is forgotten; the repaired state is written back
  - the arrangement is app-wide, unless a project tracks its own (TASK-249, OpenSpec change
    `ops-rail-per-project`): Settings' **Track the rail arrangement for this project separately**
    - ticked, the project (the repository root of the Active Directory) gets its own order and
      hidden set in the state file (`projectRails`), starting as a copy of the app-wide one; drags,
      hides, shows and Reset the rail change only it
    - another project shows its own arrangement if it has one, else the app-wide one; the rail
      switches when the Active Directory moves to another repository
    - unticked, the project's arrangement is dropped and the app-wide one shows
    - it gets the same repair as the app-wide one; without a project the box is disabled
  - History and Log show a short "not built yet" note until their views arrive
- Help lists every key the app has; it works without a connection too
  - the key groups stand in at most two columns; the groups keep their order and the columns even
    out in height; the table scrolls when a screen is too short for every group
  - two columns from 720 px of pane width, else one
  - a column is at most 600 px, with extra distance between the two; a wider pane centres the table
  - a column never goes below 250 px, and below that the right edge is clipped
  - a window resize freezes the table, scales it uniformly to the new width, and reflows once
    150 ms after the last width change; descriptions are one line while resizing and wrap at rest
  - a Mouse group lists what the clicks, the wheel, the middle button, the back button and the rail
    drags do (Shift+wheel, middle click, click, right click and Ctrl+click on a checkbox,
    Ctrl+click on a task, the back button's previous place, a dragged rail icon)
  - the text is selectable
  - each key row: the keys, then the description right after them; the key column is as wide as the
    group's widest key, so descriptions line up inside a group and sit close to their keys
  - key labels: every key in the accent colour; the `+` of a chord and the `,` between alternatives
    in a near-background colour; arrows as thin chevron icons; no slash between keys: single keys
    that go together are written together (`jk`, `hl`), longer ones are separated by a space
    (`gg  G`, `[c  ]c`); the left bracket comes first
  - descriptions are words ("next or previous item"), not slashes; the navigation rows just say
    "navigate", the Shift row "scroll fast"; Tab and Shift+Tab are two rows
  - typing anywhere searches: the matches of the typed text are highlighted in keys, descriptions
    and group titles; `/` empties the field and the highlights, Esc empties it and leaves, Enter
    leaves and keeps the highlights
- collapsed: icons only, hovering shows the mode name as a tooltip;
  expanded: hovering shows the brief explanation (see above)
- hovering an entry paints its icon the Active Directory's amber (`C.folder`); nothing moves, resizes
  or animates, and a key press hides the hover until the pointer moves (input-modality-aware)
- a rail entry shows the pointer cursor; its tooltip waits 1200 ms of rest and the wait starts again
  on every pointer move, so a pointer crossing the rail never leaves a bubble behind
- the selected mode has an accent bar on its left edge and a brighter icon
  - nothing opens under a mode, so the rail never moves; the diff views of Pull request and Changes
    are in the view bar above their panes (see Pull request)
- the mouse wheel over the rail steps to the previous or next mode, like Alt+[ and Alt+], round the ends
- every mode switch (Alt+[ / Alt+], Alt+1..9, a click on the rail, the wheel) gives the keyboard to the
  mode shown, not the rail (TASK-247)
  - each mode keeps the element that had the keyboard when it was left (a list, a pane, a field) and
    gets it back; the mode's state keeps the item in it, so the row I was on is the row I return to
  - the first visit, or an element that is gone: the mode's own first pane
  - the rail is never kept as a mode's place: Tab to the rail, then a switch, and the mode left keeps
    what it had before
- the rail is one stop in the Tab cycle, in front of the first pane (not each mode in it)
  - while it has the keyboard, a cursor starts on the current mode; Up / Down move it over the
    expand / collapse button and the modes; Enter, Right or Space presses the button, or switches
    to the mode and goes into it; Esc goes back (where the mode had the keyboard); `<` collapses
    the rail and `>` expands it
- a click switches the mode
  - `<M-]>` and `<M-[>` go to previous / next mode. next is down
- visible at all times, also while not connected; a mode picked then shows once the app connects
- modes stay alive in the background, so switching back keeps their selection and scroll position
- no repo name and no current branch here; they are in the Active Directory header.
- Active Directory header (TASK-248, `lib/ui/active_dir_header.dart`): a strip at the top of the
  window, right of the rail, the whole width of the mode area
  - the Active Directory (folder icon in the folder amber) and the current branch, each with a
    tooltip; it follows a branch switch or a new directory at once
  - a checkout from the branch switcher shows the new branch at the click, with an ellipsis
    (`feature…`) until the repository reports it as the head; a failed checkout shows the old branch
    again (`Session.switchingTo`, cleared after 15 s at the latest)
  - one widget for the modes about the repository: Pull request, Changes, Add and Ignore, History,
    Log; Tasks, Repos, Settings and Help have none, nor does the start screen
  - it is not a control: no click, the plain cursor
- Repos mode, a folder icon
  - its icon comes after all other mode icons, not anchored to the bottom of the rail
  - see "Repos mode" below
<!-- }}} -->

### Debug bar

<!-- {{{ debug bar -->
- for finding out where the focus goes; off at start, toggled with the bug button in the status bar
  or the `b` key (not while typing in a field, and not in Help, where `b` is search text)
- the status bar's Inspect button (debug builds only) is separate: it turns on Flutter's widget
  select mode, which names the Flutter class under a click, not the role this bar shows
- a pane above the status bar that takes its height from the mode area (not an overlay)
- three lines high, made of boxes (a border, rounded corners, a margin around each) so neighbours read
  as separate widgets: the focus box and the network monitor
- in the focus box, items stack three to a column and continue in the next column, so it never
  becomes one long line; what does not fit next to the network monitor is cut off
- each item is "Label: value" with the colons of a column on one line:
  - Focus: the focused element by its role in the interface (not its class), e.g. "Commits list",
    "Base revision field", "Mode rail", "Task detail"
  - Back: the label of the place the mouse's back button would show, or `none`; it updates as the
    stack changes
  - clicking the Focus value opens a dialog, "Focus path": the path of the focused element in the
    focus tree from the root down, each node by its label (an unlabelled node by its widget type),
    joined with ` > `; the text is selectable with the mouse
  - Mode, then the mode's state: in Pull request the commit under the cursor ("3 of 8" and its
    short hash), file and hunk; in Changes file (staged or not) and hunk
  - Key: the last key pressed
  - Mouse: the last mouse event: a button going down or up (Left, Middle, Right) and the wheel
    (down, up), with the modifiers held; moves are not shown
  - the bar reads the focus and the mode's state again after every key, click and wheel step
  - a click in a pane makes it the active pane, as a key that goes there does (Pull request: files,
    commits, diff; Changes: STAGED, CHANGES; Tasks: Facets, list), so "Focus" follows the mouse too
- roles come from a table (`focusRoles` and the pane tables in `ui/debug_bar.dart`): a focus node
  has a label, the label has a role; a node that serves several panes (Pull request, Changes,
  Tasks) takes its pane from the mode
- the network monitor, a box at the right: the health of the conversation with Neovim, three lines,
  refreshed twice a second
  - Requests: how many were sent in the run, per second over the last 5 seconds, and how many failed
  - Waiting: how many requests wait for an answer now, the most at once, and the oldest one's wait
    (the queue; red when more than 5 wait or one has waited over 500 ms)
  - Answers: median (p50), p95 and the slowest answer time (the percentiles over the last 200 answers)
  - the numbers come from `RpcStats` (`lib/rpc/stats.dart`), which `NvimRpc` feeds on every request
  - a click on the monitor opens a modal, "Requests to Neovim": the requests waiting now and the 30
    slowest of the run, slowest first, each with
    - how long it took (or has waited), red from 500 ms
    - what it is: the Lua function (`nvimos.git.diff_file`) or the RPC method, and its first argument
      when that is text (a path, a branch)
    - which functions of the app asked, nearest first (`ChangesState._loadDiff ← _ChangesViewState._pick`),
      read from the call stack when the request is made
    - when it was sent (time since the app started) and "(failed)" for an error
  - Refresh in the modal reads the numbers again; all of it is kept in memory for this run only,
    never written anywhere
<!-- }}} -->

### Status bar

<!-- {{{ status bar -->
- appears at the bottom of the app
- Neovim's current file and cursor (live), the backend, connection state; the Active Directory and the
  current branch moved to the Active Directory header (TASK-248)
- at the right end, a bug button shows and hides the debug bar (see "Debug bar")
- in a debug build, a Copy state button puts what is on screen on the clipboard as text, for
  asking about it
  - a header: focus, mode, and the mode's own state (Tasks: view, selection, project, filter)
  - then the visible text, pane by pane (mode rail, header, status bar; Tasks: facets, task list,
    task detail), one screen line per line; other modes' panes are listed together as `screen`
  - inline code stays in its sentence; a selected change is named by its folder
  - what is scrolled out of sight, hidden modes and the debug bar are left out; icons and colors
    are not described
  - a note says it was copied, and lands in the Log
- in a debug build, an Inspect button sits beside the bug button: it toggles Flutter's widget
  select mode (`debugShowWidgetInspectorOverrideNotifier`); a click then outlines the element under
  the pointer and names its Flutter class; the button is lit while on; release builds have no button
- in a debug run (`make run`, `make live`), Hot reload and Hot restart buttons sit after the
  connection: the clicked one pulses between muted and yellow until its action is done (a restart
  until the new app replaces this one), and neither takes a click meanwhile; a failure stops the
  pulse and shows the error
- the status bar and the debug bar are the window's bottom bar, so snackbars slide in above them
<!-- }}} -->
