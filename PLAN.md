<!-- vim: set nowrap fdm=marker: -->

---

# Plan: Ops (nvimos-poc-frontend)

A Flutter desktop app for Windows. Linux, Android and Macos versions will be implemented later.

Ops works on a local repository with no editor, through `lib/local` (`RepoBackend`). The Neovim
backend (relay, `nvimos/relay`) is optional and is used for the live editor and for a checkout on
another machine or in WSL. See that repository's PLAN.md for the protocol.

Editor actions in a local folder (TASK-160, changed by the user on 2026-12-04):

- every action that opens a file (`o`, a click on a diff line, Open in the Tasks panels, the
  palette) opens it in the editor Settings names (nvim-qt, VS Code, ...) at its line, through
  `ExternalEditor` (`lib/local/external_editor.dart`); the buttons say "Open in editor", with
  Neovim connected "Open in Neovim"
- a file as of a revision (a deleted line in Pull request, a narrowed commit) is written as a copy
  to `<temp>/ops-show/<rev>/<path>` and opened there; edits to it change nothing
- folders go to the system's opener, or to the editor when Settings says so (FOLDERS)
- only what needs a live Neovim stays out: the live cursor in the status bar, and reading a
  buffer's text; nothing is drawn for them, so nothing fails
- no editor set, or one that cannot start: the action shows a message, it does not throw

## Current modes (2026-11-19)

- **Pull request** — two local branches as a review.
- **Changes** — the working tree against HEAD, with files, hunks and commit.
- **Add and Ignore** — the file-first list: add, untrack, ignore and delete.
- **History** — branches and commits as a graph, each commit's detail and diff (first cut).
- **Tasks** — Backlog.md and OpenSpec as the planning database.
- **Repos** — the repositories found around the current folder; start-dirs are hints.
- **Settings**, **Log**, **Help**.

`ops.exe <directory>` opens a local repository; a `host:port` argument connects to Neovim.

## Main functionality

- In the style of GitHub Desktop, present two local branches for reviewing as a pull request.
  For example, what llm-agents did overnight.
  This is the Pull request mode.

- The Changes mode shows current working tree changes against HEAD.
  In other words, local changes.

- The Tasks mode imitates the commercial app Linear, doing more or less the same thing,
  but using the markdown files of openspec and backlog.md as a database of sorts

- The Repos mode picks the Active Directory, the repo the other modes work on.

## Original app description

The initial idea is in these files. They are the foundation and give agents context
when building or improving a version, and they will be revised over time.
Where they disagree with this plan, the plan wins.

- `~/es/nvimos-meta/poc-nvim-backend/flutter.md`
- `~/es/nvimos-meta/poc-nvim-backend/flutter-project-man.md`

## Conventions

### Not normative

A section marked _not strictly normative_ describes the current implementation
and the desired behavior for a future one, but it is not a requirement.
An agent may follow it or implement something better.

## General requirements

- The app is continuously in sync with a running Neovim instance that serves as the backend.
- Any errors from the backend should replace their view or ui-element and be selectable text (the trace).
  - errors from actions (stage, commit, archive, ...) show as a short snackbar
    with a Details link that opens the selectable trace

- Modals (the discard, merge and archive questions, the forms)
  - the title and the text of every modal are selectable, so a warning can be copied or quoted
    - one drag selects across the title and the text
    - the buttons, chips and pickable rows are not part of the selection: they stay buttons, with the
      pointing hand and a tooltip saying what they do
    - Esc closes every modal
  - a question with one action is the shared `ConfirmDialog` / `confirm()`
    (`lib/ui/confirm_dialog.dart`): discard, delete, archive, and the merge's unsaved buffer and rebase
    offer
  - a question with more ways on has its own modal under the same rule: the checkout modal
    (`lib/ui/checkout_dialog.dart`, see the branch switcher in Changes) and the merge's overlap modal
    (`lib/ui/merge_dialogs.dart`)
  - the form modals (new task and new change in `DialogFrame`, new milestone, Ignore, the commit
    message) are selectable too, their fields typing and selecting as usual
  - the command palette is the exception (a list of actions, no prose)
  - a new modal uses the shared question modal, or follows this rule

- The app runs on Windows, macOS and Linux (2026-12-01); each release has a build for all three
  - paths are handled the platform's own way, in a platform agnostic manner: no Windows path is
    hardcoded anywhere in the app
    - build, split and compare paths with Dart's `package:path` (`hostPaths`, `lib/local/paths.dart`),
      `Platform.pathSeparator` and `Uri.toFilePath`, never by writing `C:\...`, a drive letter or a
      backslash into a string
    - per-user folders come from the platform's convention (the user's profile or `HOME`, the app-data
      folder of the system), not from a Windows variable alone
    - plain paths need no abstraction of their own: Dart has it
  - programs are found the platform's own way
    - one small helper decides the file name and the search (Windows: `.exe`, then `.com`, `.bat`,
      `.cmd`; Linux: the bare name; macOS: the bare name, plus the folders a Mac keeps programs in);
      callers ask it for `nvim`, never for `nvim.exe`
    - a Windows-only thing (a network share path, a batch file run by `cmd.exe`, a shortcut) is
      guarded by the platform and says so
  - watching a folder tree goes through `TreeWatch` (`lib/local/tree_watch.dart`): Windows and macOS
    use one recursive watch, Linux has none, so it gives every folder its own watch and arms a new
    folder when it appears. The repo and planning watchers only hand it a handler and a skip rule;
    nothing else asks which system it is on
  - tests follow the same rule: the same paths and program names as the app, from the host's own
    conventions; a test of something that only exists on Windows is skipped elsewhere with a
    reason that names TASK-245
  - CI runs the tests on Windows, Linux and macOS (Apple silicon, M1 and newer; older Intel Macs are not supported, so
    not tested), and each platform's build starts after its own tests pass; it builds all
    three platforms (`triage.yml`, for Git flow `bugfix/*`, `hotfix/*` and `release/*` branches)
  - release files carry the platform and the architecture in the name, then the version:
    `ops-windows-x64-<version>.zip` (and `-single.exe`), `ops-macos-arm64-<version>.dmg`,
    `ops-linux-x64-<version>.AppImage` and `.tar.gz`

- The Mouse is the main input device. All actions are mousable.
  - an interactive item shows the pointer cursor (the pointing hand) and has a tooltip saying what it
    does, including a hidden button like the sign of a diff block
  - one exception: the file rows of the file lists keep the plain cursor
  - no double clicks: a click acts on the release, never held back to see whether a second follows
    (Purrage's double click to open went; Open is in the row menu)
    - the one exception: a double click on a resizable pane's edge resets its width (a click there
      does nothing, so nothing waits)

- Keyboard inputs for navigation, switching modes, toggling or selecting items
  - use imagination if needed or follow vim/neovim conventions
  - or/and interpret how vimium does things
  - or/and interpret how vifm does things
  - imagining/interpreting keys applies if the spec does not says which keys to use and how and what for

### Keys

From vim, fugitive and vifm conventions; all built. The Help mode (`?`) lists them in the app.
Keys act on the focused pane; while a text field has focus, keys type into it,
except Esc (leave the field), Enter (confirm) and `?` in an empty search or filter field (Help).
`/` and `?` share a key on many layouts, so both go by the character typed, not by the key.
A plain-letter command does not run while Alt or Meta is held without Ctrl; Ctrl+Alt (AltGr) still
types its character, brackets and braces included.

<!-- {{{ keys -->

Global

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `M-]` / `M-[`      | next / previous mode (next is down the rail; the mouse  |
|                    | wheel over the rail does the same); the keyboard goes   |
|                    | into the mode, where it was when the mode was left      |
|                    | (first visit: its first pane), never to the rail        |
| `M-1` … `M-9`      | mode by its place on the rail; the keyboard goes into   |
|                    | the mode, as `M-]` does                                 |
| `Ctrl+B`           | expand / collapse the sidebar                           |
| `Ctrl+Shift+C`     | the commit message as a dialog over any mode (same text |
|                    | as the Changes field): Accept commits what is staged,   |
|                    | Hide / X / Esc / click outside keep the text, Cancel    |
|                    | clears it; resizable text area, about 90 x 6, size kept |
| `<` / `>` (rail)   | collapse / expand the sidebar, while the rail has the   |
|                    | keyboard                                                |
| `Ctrl+K`           | command palette: every action and record (Tasks)        |
| `?`                | the Help mode: this key table; it remembers the mode and the element that had the keyboard (the list, pane or field, with the cursor the mode keeps), and `?` again in Help goes back there (Help reached from the rail or Alt+9 has nowhere to go back to: `?` stays). It works from every list and pane, and from a search or filter field that is empty (Repos and Add and Ignore filters, Tasks filter, History search and path, Help search); a field with text, the commit message and the other fields type it |
| `Shift+P`          | the Pull request mode with the head picker focused and  |
|                    | its list of branches open (any mode, Help too; not while|
|                    | typing in a field)                                      |
| `gi` (rail focused)| the first input of the mode shown: Pull request base,   |
|                    | Changes branch switcher, Tasks and Repos filter,  |
|                    | Help search                                             |
| `b`                | show / hide the debug bar                               |
| `Ctrl+Arrow`       | jump to the pane in that direction (PR: head picker,    |
|                    | FILES, COMMITS, diff, the rail; Changes: branch         |
|                    | switcher, STAGED, CHANGES, message, diff, the rail)     |
| `Tab` / `S-Tab`    | next / previous stop, in visual order (left column top  |
|                    | to bottom, then the right), wrapping round, as in a     |
|                    | Windows or HTML page. PR: base, head, files, commits,   |
|                    | diff. Changes: branch switcher, CONFLICTS (only while   |
|                    | there are any), STAGED, CHANGES, commit message, diff.  |
|                    | Tasks and Repos: filter, list. The mode rail is one     |
|                    | stop in front of the first (not each mode in it)        |
| `/`                | filter the list (Tasks, Repos)                          |
| `.`                | widen or narrow the detail panel (Tasks)                |
| `r`                | Tasks: read every planning file again (the button by the project name too) |
| `Shift+wheel`      | over a list: the cursor moves Settings' wheel step (5 rows by default) |
| middle click       | over a list: the wheel steps the cursor one row (like Up / Down) or scrolls |
| back button        | the previous place: a task link, a review, a mode switch, a markdown link |
| forward button     | redo the jump back undid (a markdown link in the preview) |
| `Esc`              | leave the filter, close a panel, undo a narrowing       |

Any list (files, commits, branches, dirs, tasks)

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `j` / `k`, `Down` / `Up` | next / previous item; in a diff, scroll 3 lines   |
| `S-Up` / `S-Down`, `K` / `J` | in a diff, scroll 10 lines                     |
| `{` / `}` (Shift+[ / Shift+]) | three items up / down in a list (PR, Changes, |
|                    | Tasks, Repos); no hop to another pane                   |
| `h` / `l`, `Left` / `Right` | from a list to the diff / back (PR, Changes)    |
| `Down` past the last item | the pane visually below the list; `Up` past the    |
|                    | first item: the pane above (PR: head picker, FILES,     |
|                    | COMMITS; Changes: branch switcher, CONFLICTS, STAGED,   |
|                    | CHANGES, commit message)                                |
| `gg` / `G`         | first / last item                                       |
| `Ctrl+D` / `Ctrl+U`| half a page down / up                                   |
| `PgDn` / `PgUp`    | a page less one item down / up (TASK-254): the row that |
|                    | was last on screen ends up first (Page Up: the first    |
|                    | ends up last); in a list the cursor moves as many rows; |
|                    | in the diff, the preview, Help and Log a view less one  |
|                    | line; the step follows the view's height, at least one  |
|                    | item, stopping at the ends                              |
| `Enter`            | open or pick the item                                   |
| `zo` / `zc`        | unfold / fold the selected file's folder (PR files)     |
| `zR` / `zM`        | expand / collapse all folders                           |
| `o`                | open the item in Neovim (not in a local session)       |

Pull request

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `i`, `gi` / `2gi`  | focus the base picker / the head picker (go input)      |
| `Left` / `Right`   | in a picker's list, on a remote's header: close / open  |
|                    | the remote (elsewhere they move the caret)              |
| `F5`               | in a picker's list: fetch the remote under the cursor,  |
|                    | all of them on a local branch (also in Changes)         |
| `gs`               | swap base and head                                      |
| `[f` / `]f`        | previous / next file                                    |
| `]c` / `[c`        | next / previous hunk                                    |
| `v`                | unified / side-by-side (also in Changes)                |
| `Z`                | next view: unified, split, merge (also in Changes)      |
| `zw`               | toggle line wrapping                                    |
| `zh`               | toggle hunk headers                                     |
| `Enter` on a commit| narrow to that commit; `Esc` returns to the full range  |

Changes

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `C` (Shift+C)      | the branch switcher: Changes mode, field focused, list  |
|                    | open (any mode, Help too; not while typing in a field)  |
| `gi`               | focus the branch input, list closed (go input), in Changes |
| `Enter` on a remote| detach, track it or ask, as Settings (Git tab) says;    |
| branch in the list | Tasks branch marks and stack features are quiet while   |
|                    | detached                                                |
| `]c` / `[c`        | next / previous hunk; the keys below then act on it     |
| `Space`            | stage or unstage the current hunk, or the file: in      |
|                    | CHANGES it stages, in STAGED it unstages                |
| `t` / `u`          | stage (track) / unstage the current hunk, or the file   |
| `X`                | discard (asks first)                                    |
| `cc`               | focus the commit message                                |
| `Ctrl+Enter`       | commit (in the message field); `Esc` back to the files  |

Tasks

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `c`                | new task (lowercase only: Shift+C is the branch switcher) |
| `t`                | cycle the status                                        |
| `p`                | cycle the priority                                      |
| `A`                | this project / all projects (shared planning folder)    |
| Ctrl+click a file  | open it in a new nvim-qt (detail panel)                 |
| `Esc`              | close the detail panel                                  |

Add and Ignore

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `Space`            | add the highlighted files; staged ones are untracked (a toggle, as in Changes) |
| `t` / `u`          | add (stage) / untrack the highlighted files             |
| `i`                | ignore: choose the scope, the rule and the ignore file  |
| `I`, `Shift+Space` | ignore at once: a plain rule in the project `.gitignore` |
| `x`, `Delete`      | delete the highlighted files: the trash or for good, as Settings says (a question only if Settings asks) |
| `p` / `v`          | the one side pane: the ignore rules / the preview of the files (the same key again hides it; the view is remembered) |
| `T`                | Add and Ignore: all files, every tracked file too in a Tracked section (again: only the changed and untracked; remembered) |
| `e`                | mark: highlight / un-highlight the cursor row ("use", as in a game) |
| `S-Up` / `S-Down`  | extend the highlight                                    |
| `Ctrl+A`           | highlight every row                                     |
| `r`                | reload the list                                         |
| `gi`, `/`          | focus the filter field                                  |
| `1 2 3` / `f x d`  | Ignore dialog: scope this file / extension / folder     |
| `j` / `k`          | Ignore dialog: the file the rule goes into              |
| `Enter` / `Esc`    | Ignore dialog: write the rule / close without writing   |
| `Tab`              | Add and Ignore: the pane switch, then the pane: the ignore list and lines, or the preview |
| `j` / `k`          | Ignore panes: pick a file / move the line cursor; preview: scroll it |
| `h` / `l`          | Ignore panes: between the file list and the lines       |
| `Ctrl+Arrow`       | Ignore panes: jump between the panes                    |
| `Enter`            | Ignore panes: open the file, or the line, in the editor |
| `Delete`           | Ignore panes: delete the line (Undo in the notice)      |
| `Shift+wheel`      | Ignore panes: scroll the lines                          |

History

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `j` / `k`          | next / previous commit (the files, in the file list; scroll, in the diff) |
| `l` / `h`          | graph → files → diff, and back (`l` shows a hidden detail); from the graph, `h` goes to the rail |
| `Enter`            | in the files: show the diff                             |
| `gg` / `G`         | first / last commit                                     |
| `t`                | the next wider range (from the full history back to 7 days), as the range label |
| `c`                | the timeline / grouped by stack                         |
| `f`                | only this commit's stack (and where it starts); again: everything |
| `b`                | choose the branches to draw: the picker with ticks, local and remote; kept per repository, none ticked is the default branches |
| `u`                | the map of the current branch and the local branches not merged into it; again or `Esc`: the history |
| `/` / `p`          | the search field (message, author, hash) / the path field; Esc or Down: back to the list |
| `Esc`              | clear the filters                                       |
| `m`                | on a merge: what the merge itself did / everything it brought in |
| `y`                | copy the commit's hash                                  |
| `r`                | reload the graph                                        |

Repos

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `Enter`            | make the dir the Active Directory                       |
| `n`                | toggle "New Neovim per directory" (Neovim only; hidden  |
|                    | in local)                                               |
| `gi`               | focus the filter field (go input)                       |
| `Esc`              | leave the filter, then clear it, then the start screen; there: back to the list |
|                    | (the Start / Repos chip does the same toggle)                                   |

Start screen (not connected, or `Esc` in Repos)

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `j` / `k`, `Down` / `Up` | next / previous recent entry; past the last: the folder field, `Up` there: back |
| `Enter`            | open the recent entry                                   |
| `Delete`           | forget the recent entry                                 |
| `Tab` / `Shift+Tab` | every field and button in visual order, then the mode rail |
| `Left`             | from the list, or the start of a field: the mode rail   |
| `/`                | in Repos: the filter field, which narrows Recent; `Esc`, `Down` or `Tab` back to the list, `Enter` opens the first match |

Settings

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| `h` / `l`, `Left` / `Right` | on the tab row: the previous / next tab; stops at the first and the last |
| `Tab` / `S-Tab`    | rail → tab row → page → rail, and back                  |
| `Left`             | on the page: the rail (in a text field it moves the caret) |
| `j` / `k`, `Down` / `Up` | scroll the page 3 lines (`Shift`: 10); `PgDn` / `PgUp` a view less one line; the mode takes the keys on a switch |
| `?`                | Help, as in every mode (`/` is the character, not the key it shares) |
| `/`                | the search field above the tabs: it filters the settings of every tab, grouped by tab, matches marked (every word a start of a word of the label, description, choices, extra words or tab name); the controls work in the results; `Down` goes into them |
| `Esc`              | in the field or the results: clear the search, the tab that was open comes back |

Help

| Key                | Action                                                  |
|--------------------|---------------------------------------------------------|
| arrows             | from key to key, the key moved to scrolled into view; `Up` / `Down` in the column, `Left` / `Right` the next column on the nearest key; at an edge nothing moves; from the mode itself, the first key in view |
| letters, `/`       | the search field (letters are search text in Help)      |

Back

- The mouse's back button (X1) goes to the previous place, as in a browser. A jump records where
  the user was; the button pops one place at a time and does nothing when there is none.
- The forward button (X2) redoes what back undid, for jumps that say how to show where they went
  (a markdown link in the preview); the others are back-only. A new jump drops the forward trail.
- A place is a restore, not a route: the modes stay alive, so going back shows the right mode with
  the selection, detail panel and scroll it had.
- What records a place:
  - a task link: a `TASK-n` in a description, a note or a check, a dependency chip, the task under
    a change or spec. Back reopens the task the link came from (its detail stays open)
  - a review: opening a task's or proposal's branch in Pull request. Back returns to Tasks with it
    selected
  - a task or proposal id in a review (the commit marks). Back returns to Pull request
  - opening a project (the Active Directory's first mode)
  - the automatic open on connect counts as opening a project: back returns to the start mode
    (Pull request). Kept deliberately; the proposal in `nvimos-meta` has the longer argument
  - a mode switch (a rail click, Alt+1..9): back returns to the mode that was shown
  - not a step (Alt+[ / Alt+], the wheel over the rail): stepping through four modes is one walk,
    not four places to go back through
- A restore may show a mode that is hidden now: hiding means "off the rail", not "cannot be shown";
  the place the user came from wins. A deliberate choice, not an oversight.
- `ui/nav_history.dart`: `NavHistory` holds up to 50 `NavPlace`s (a label and a `show` restore;
  `push(from, to:)` adds the destination that forward shows);
  `NavScope` hands it to every view. The shell owns it, listens for the back button at the root, and
  every jump records once, through `_setMode` (`_review` records the review as one place).
- A view that adds another kind of jump records a `NavPlace` with the state it leaves behind; the
  button needs no per-view handling.

<!-- }}} -->


### How errors are shown now

_not strictly normative_ <!-- {{{ -->

- An error Neovim returns for a request becomes an `NvimError` (`lib/rpc/client.dart`)
  - `message` is Neovim's full text, including the Lua `stack traceback`
  - `short` cuts the traceback and the `Lua:` / `Vim:` / `nvimos:` prefixes
  - `toString()` gives `NvimError(<method>): <message>`, the full text with the trace.
- Loading errors replace the view, with the trace
  - Pull request: `PrState` keeps `'$e'` in `error`,
    and `PrView` shows it in place of the diff (`lib/ui/pr_view.dart:111`)
  - Tasks: `Workspace` keeps `'$e'` in `error`,
    and `TasksView` shows it while nothing is loaded (`lib/ui/tasks/tasks_view.dart:503`)
  - both go through `Empty` (`lib/ui/widgets.dart`): centered small muted `Text`,
    which is not selectable.
- Action errors show as a snackbar at the bottom, without the trace
  - stage, unstage, discard, commit, open/show in Neovim, task edits, archive, new task/change
  - they run through `Session.run`, which returns `NvimError.short`
  - the snackbar disappears after a few seconds, and its text is not selectable
  - it is dark like the rest of the app (the theme's surface color, a border, rounded corners) and has
    an X that closes it; it floats above the status bar and the debug bar, not over them
- Connection errors show under the address field on the connect screen, without the trace
  - `Session` keeps `NvimError.short`, or "no Neovim listening on <address>" for a refused socket
  - plain `Text`, not selectable.
- Changes: `ChangesState` keeps loading errors in `error`, but `ChangesView` never shows it;
  the view stays as it was.
<!-- }}} -->

## Decisions

_not strictly normative_

Initial one shot vibe code decisions (this section will disappear, it serves as notes, or running ideas).

| Topic       | Choice                                                                             |
|-------------|------------------------------------------------------------------------------------|
| Platform    | native Windows app; Flutter in `C:/tools/flutter`, Visual Studio 2022 C++ tools          |
| Connection  | TCP 127.0.0.1:6666 (`nvim --listen` or `:NvimosServe`); Dart can't open named pipes; supported remote is SSH port forwarding (see SECURITY.md); non-loopback is marked `remote, unencrypted` and not saved in Recent |
| Git         | the app runs no git itself; everything goes through the backend's `git.*`          |
| Editing     | Primarily in Neovim if it's open as a non-headless instance |
| Reference   | Purrage (`C:/Users/jazzo/ws/Purrage`) is the app Ops ports Add and Ignore and Repos from: its views, its `Prefs` and its `PLAN.md` are the reference when the two disagree about those modes |

### Porting Purrage (2026-11-19)

_not strictly normative_ — what the port settled, so it is not decided again by accident.

- The two ported modes keep Purrage's look where the user asked for it, and the app's own look
  elsewhere: folder/name columns and the folder amber from Purrage; the app's type scale, tints and
  icons
- no hover-only row buttons in either mode: Add and Ignore's buttons are always there, Repos has
  none, and every row action lives in the right-click menu (`HoverRow.onContextMenu` → `showMenu`,
  32 px items with a tooltip each)
  - exception, by the user (2026-11-19): the lines of the Ignore panes keep their hover buttons
    (Dirname, Delete) and also get a right-click menu (`ops-ignore-pane`)
- hover is input-modality-aware (Zed's GPUI rule): a key press suppresses the hover look, and the
  hover-only controls, until the pointer moves or a button goes down; a row scrolled under a resting
  mouse must not light up
- the side pane is one view at a time, remembered, with a remembered width — two independent toggles
  (rules _and_ preview open at once) were tried and dropped
- Add and Ignore's list steps with the wheel like every list, as in Purrage: Shift + wheel moves
  Settings' `wheelStep` (5 rows), the plain wheel the small move (a scroll, or one row in the wheel
  mode)
- the Ignore dialog writes only inside the repository: the folder's `.gitignore` (for a folder row,
  one inside it, whose rule is `*`), the project `.gitignore`, and `.git/info/exclude`
  - the global ignore file is real git (`core.excludesFile`) but is not offered: on this machine it
    is a `.txt` outside the repository, and the user does not want the dialog writing it
  - "root" means the repository root everywhere in the code and paths, but the dialog says _project_
    for the rule file at that root (`IgnoreTargetKind.projectGitignore`)
- Settings: Purrage's eight settings all exist here, and the delete pair (trash or for good, and
  whether to ask) is Purrage's default: the trash, and no question
- what the local backend lists: `git status --porcelain --untracked-files=all`, so untracked files
  come one by one and a folder row only arrives from the Neovim backend
  - a test repository with an empty `src/gen/` shows `?? src/` (git collapses it); to get
    `?? src/gen/` a test tracks a file in `src/` first

## Architecture

This section describes where the code lives and what the responsibilities of the different directories are

Everything is under `lib/`; `main.dart` reads the address and starts the app.

- `rpc/`
  - `client.dart`: msgpack-RPC client over a TCP socket
    - requests with ids, responses, notifications as a stream
    - `NvimError` for errors Neovim returns (full message and a `short` form)
  - `msgpack.dart`: its own msgpack encoder and streaming decoder, no package
  - `stats.dart`: counts of the requests sent, how many wait for an answer, the answer times and
    the slowest requests (the debug bar's network monitor reads them)
  - `call_origin.dart`: what a request is and which app functions asked, from the call stack

- `backend/`
  - `backend.dart`: typed wrapper around the plugin, one RPC connection
    - checks the backend API version on connect
    - `attach`, `getText`, `open`, `show`
    - `git.*`: branches, log, diff, status, stage/unstage/discard (file and hunk), checkout, commit
    - `gitignore.*`: load the panes, untracked discovery, read, append, replace, insert, create
    - `files.*`: list, read, set lines, move, create, run a CLI
    - `jobs.*`: start and cancel
    - turns `nvimos` notifications into typed events, checks `seq` per domain, resyncs on a gap
  - `models.dart`: typed views of the plugin's maps (cursor, branches, commits, diffs, status,
    jobs, `IgnoreFileRef`, `IgnoreSnapshot`, `IgnoreAppend`)

- `local/`
  - `repo.dart`, `git_repo.dart`, `local_backend.dart`: the local backend's git and file seams;
    `LocalBackend` implements the ignore-file API by translating repo-relative refs under its root
    and delegating to `Repo`; `Repo` keeps the file reads/writes and `git ls-files` discovery
  - `ignore_rules.dart`, `ignore_edits.dart`: pure ignore-rule building and line logic (Dirname,
    Flip, the line a write landed on, the rows a write moved), unit-tested on their own;
    `dead_rules.dart` is the dead-line check over a file and the rules above it
  - `git_command.dart`: the one door to git (`GitCommand`); the local backend, `Repo` and the merge
    flow start git only through it, never through a shell
    - every call: `core.fsmonitor=false`, `core.pager=cat`, `core.editor=false`,
      `sequence.editor=false`, `GIT_TERMINAL_PROMPT=0`; `diff`, `show` and `log` also
      `--no-ext-diff --no-textconv`
    - file names given after `--` are names, not patterns (`[`, `]`, `*` mean themselves); History's
      path field and the file listing still take patterns
    - the editor `git var GIT_EDITOR` names is the user's: a repository's `core.editor` is not offered
    - before a command that writes (add, rm, commit, checkout, restore, apply, stash, merge,
      merge-tree, read-tree, rebase, worktree add) the configuration is listed; when the repository's
      own (config, worktree config, included files) names a program, the command is refused with one
      notice naming the file and the keys, to be run in a terminal by a user who trusts the repository
      (`git_preflight.dart`)
      - `filter.*.clean|smudge|process`, `core.fsmonitor` (a boolean passes), `core.hooksPath`,
        `core.sshCommand`, `credential.helper`, `merge.*.driver`, `gpg.program`, `hook.*.command`
      - the system and global configuration are the user's own and pass
    - the app runs no hook, the user's global ones included: `core.hooksPath` is an empty folder
      (`%TEMP%/nvimos-ops/no-hooks`, a write is refused while something is in it) and commit gets
      `--no-verify`
      - a repository with hooks gets one notice per opening, naming them: commit in Neovim or a
        terminal to run them
  - `hidden_write.dart`: writes a dot file that Windows keeps hidden; `trash.dart` sends files to
    the OS trash; `files.dart` is the local Tasks-mode file seam
  - `shell_launcher.dart`: the one door to the system's shell (`ShellLauncher`, a fake in tests):
    URLs, folders and files opened as a double click does, and programs given a window of their own;
    `shell_execute.dart` calls `ShellExecuteW` through FFI on Windows, `open` / `xdg-open` elsewhere
    - nothing starts through `cmd /c start`: a folder name with `&` stays a name
    - a bare program name is looked up on `PATH` only, never in the working folder
    - a batch shim (`code.cmd`) is run by `cmd.exe` all the same, so it is refused when an argument
      holds `& | < > ^ ( ) % ! "` or its own path one of those but the parentheses; the notice names it

- `state/`: `ChangeNotifier`s, no framework
  - `session.dart`: the connection, Start Neovim, and the live state every view shares:
    current window and cursor, repo info, jobs, git change hints
  - `pr.dart`: Pull request state: branches, base and head, commits, the diff
  - `changes.dart`: Changes state: working tree status, the selected file's diff, actions
  - `nvim_launcher.dart`: finds the backend checkout and starts Neovim in its own console
  - `diff_prefs.dart`: the diff layout, wrapping, hunk headers and scroll steps, shared by Pull request
    and Changes; wrapping and hunk headers are kept between runs, the layout is not
  - `prefs.dart`: small per-user settings in `%APPDATA%/nvimos/state.json` (last-seen times, branch
    links, true / false view choices, and everything the Settings mode keeps: the editor command, the
    terminal, the folder opener, the crawl depth, the wheel step, the tooltip distance, delete to the trash and its
    question, the side pane's view and width); a file that cannot be read, or is not a JSON object,
    is renamed to `state.json.bad-<yyyy-mm-dd-HHmmss>` and a notice names that path; a missing file
    is still a fresh start
  - `settings.dart`: the Settings mode's state: detection of editors and terminals, the choices above,
    the Test button
  - `commit_template.dart`: git's commented instructions and file list for the commit message modal
  - `add_ignore.dart`, `ignore_choice.dart`, `ignore_pane.dart`: the Add and Ignore mode over the
    shared status: its rows, the Ignore dialog's choice and the Ignore panes
  - `dirs.dart`: Repos state: the hints, the crawl, the filter, the Active Directory
  - `list_pair.dart`: the sizes, folding and dominant list of two lists in one column
  - `page_stepper.dart`: Page Up / Page Down of a list whose rows and scroll live in a widget; the
    state calls it, the shown list does the step (TASK-254)
  - a git hint from the backend makes each state re-query what it shows
    - the log views (History, Pull request) re-query only when the history may have moved
      (`Session.historyChanged`): a ref or HEAD changed, a new repository, or a relay hint that is
      not only a working-tree write (`write`, `gitsigns`, `files`); a file an editor or another app
      writes doesn't reload the log (TASK-250)
    - the local repo watcher drops what git ignores (`IgnoredPaths`, `lib/local/ignored_paths.dart`):
      the list comes from one `git ls-files --others --ignored --exclude-standard --directory`,
      asked again when a `.gitignore` changes; a burst of only ignored or build-folder paths raises
      nothing, so a home folder whose `.gitignore` leaves out `AppData/` stays quiet while apps write
      there

- `tasks/`: the Tasks mode's data, pure Dart
  - `parse.dart`, `markdown.dart`, `model.dart`: Backlog.md tasks, OpenSpec changes,
    living specs, legacy notes, milestones
  - `workspace.dart`: loads the planning files through the backend, links them, keeps them in
    memory and reads again only the files the planning watcher names, filters them by project
  - `commit_marks.dart`: the tasks and proposals commit messages name, and the branches that do
  - `sorter.dart`: the sorting modes and direction of a list (the buttons are `SortButtons` in `ui/tasks/tasks_nav.dart`)
  - `edits.dart`: line-level edits that refuse to apply if the file changed meanwhile; the checkbox
    mark cycle (open, x, ., ~, n) of the Neovim tilde plugin
  - `archive.dart`, `inbox.dart`: archiving a change into its spec, the inbox
  - `browser.dart`: what the list shows: the view, the filter, the grouping and the sort
  - `milestones.dart`: which milestone holds a change
  - `deadlines.dart`, `day_clock.dart`: what is due and in which group, and the day moving on
  - `auto_status.dart`: the status a task moves to when its last box is ticked

- `timing/ui_timing.dart`: UI timing instrumentation (see Performance)

- `ui/`
  - `shell.dart`: the window, mode rail, status bar
  - `connect.dart`, `pr_view.dart`, `changes_view.dart`, `tasks/`: the views below (aka Modes)
  - `diff_view.dart`, `file_tree.dart`, `widgets.dart`, `theme.dart`: shared pieces; `HoverRow`
    declares its pointer handlers and assembles its content and decoration from named pieces
  - `nav_history.dart`: the back stack (`NavHistory`, `NavScope`) behind the mouse's back button
  - `syntax.dart`: syntax colors of the diff's code (highlight.js through the `re_highlight` package)
  - `confirm_dialog.dart`, `checkout_dialog.dart`, `commit_message_dialog.dart`, `error_view.dart`:
    the question modals, the large commit message modal, and the error pane, snackbars and the Done
    note
  - `list_pair_view.dart`: two lists in one column (STAGED over CHANGES, FILES over COMMITS)
  - `dirs_view.dart`: the Repos mode (was Directories)
  - `add_ignore_view.dart`: the Add and Ignore mode, the whole-file triage list
  - `path_cells.dart`: the two columns of a path row, `PathFolder` and `PathName`
  - `ignore_dialog.dart`: the Ignore dialog of Add and Ignore (Purrage's), over `state/ignore_choice.dart`
  - `side_pane.dart`: the right-hand pane of Add and Ignore: its view (`SideView`), a draggable left
    edge and the width the caller remembers
  - `settings_view.dart`: the Settings mode (see below)
  - `nvim_logo.dart`: Neovim's mark drawn in code, for the status bar's backend indicator
  - `input_modality.dart`: which device (pointer or keyboard) drove the UI last; hover follows it
  - `nav_keys.dart`: the one mapping of arrows, hjkl and WASD to directions
  - `key_sequence.dart`: two-key commands with counts (`gg`, `]f`, `2gi`)
  - `reveal.dart`: keeps a list's selected row in view from the real render positions
  - `page_step.dart`: the page step (TASK-254): a page less one item, from the view's height, at
    least one; for lists by rows, for the diff, the preview, Help and Log by a view less one line
  - `resizable_pane.dart`: a left pane the user drags wider or narrower
  - `wheel_mode.dart`: the mouse wheel over a list: scroll, or step through items (middle click)
  - `debug_bar.dart`: the debug bar and the role names of focused elements
  - `network_dialog.dart`: the modal with the slowest requests, opened from the debug bar
  - `mode_rail.dart`, `help_view.dart`, `status_bar.dart`: the rail, the Help mode, the status bar

- `test/`: unit tests per state and parser; `test/support/nvim.dart` runs a headless Neovim
  with the backend for the RPC and backend tests; the ignore backend contract runs against
  `LocalBackend` and a fake remote backend, and the relay's `nvimos.gitignore` has its own Lua tests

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

### Style and theme

The look is Linear's calm and density with GitHub Desktop's left pane and diff, in one dark theme.
No other part of this plan says anything about it: the first part writes down what the code does,
the second what there is to decide.

#### What is

_not strictly normative_

<!-- {{{ style now -->
- One theme, dark only
  - `buildTheme()` in `ui/theme.dart` is `ThemeData.dark(useMaterial3: true)` with the colours below
    laid over it; there is no light theme, no switch and no following of the OS
  - `MaterialApp` sets no `themeMode`
  - the window is flat: surfaces are told apart by colour and a 1 px border, there are no
    shadows (the one exception is the branch picker's popup, elevation 6)

- Colours (`C` in `ui/theme.dart`)
  - `bg` `#0F1117`: the window behind everything (Scaffold), the text on a filled pill and on a
    primary button
  - `surface` `#16181F`: the rail, status bar, detail panel, dialogs, requirement cards, code boxes
  - `surface2` `#1C1F28`: the selected row and the keyboard cursor, the debug bar, hunk headers,
    input fields, popups and tooltips, inline code and code blocks
  - `hover` `#232733`: the row under the mouse
  - `border` `#262A36`: every divider and outline, the scrollbar thumb, the empty part of a progress bar
  - `text` `#E6E8EC`; `muted` `#8B90A0` (secondary text, icons at rest); `faint` `#5C6170`
    (line numbers, disabled, ids, "not connected")
  - `accent` `#6C8CFF`, the one strong colour: the selected mode's bar, the focus border of a field,
    the primary button, checked boxes, links, key labels in Help, the active list's title, Done
  - status colours: `green` `#4CC38A` (added, connected, additions), `red` `#A02A2F` (deleted,
    errors, danger, between Firebrick and Maroon), `yellow` `#E6B450` (modified, in progress, connecting, the debug bar's text),
    `purple` `#A78BFA` (renamed, needs test)
  - `found` `#66FFB84D` (ARGB), a translucent amber: the background of search matches
  - `folder` `#E8C46B`: a directory's base name, Windows Explorer's folder amber muted for the dark
    sheet (Repos, Add and Ignore), with its trailing slash
  - `current` `#266C8CFF` (ARGB), the accent at 15 %: the active row's tint (Repos: the Active
    Directory)
  - the file list's change counts (Changes, Pull request): `+N` and `−N` in two columns each, the
    sign and the number as separate items. The number has the plain colour (`addSign` `#8FD3A8` for
    additions, `red` for deletions); the sign is 40% that colour over 60% the background `bg`. A
    file without additions (or deletions) keeps its columns empty, so the counts line up down the list
  - the diff has four colours of its own, see "The diff"
  - translucent accent shows "on" and "current": 7 % on a hovered diff line, 15 % behind a toggled
    icon, 18 % behind the current hunk header; a pill's tint is its colour at 14 %

- Type
  - UI font Segoe UI, set through the text theme; code and ids Consolas (`mono`); no font is
    bundled
  - styles `T`: `title` 14 semibold, `body` 13, `small` 12 muted, `tiny` 11 muted, `section` 11
    muted semibold with 0.6 letter spacing, `code` 12.5 Consolas with line height 1.35
  - `body` is the text of rows, menus and dialogs; `tiny` that of the status bar, counts and hints
  - sizes outside the scale: the task title in the detail panel 19 semibold, "Connect to Neovim"
    18, the dialogs' text fields 15 and 16, buttons 12.5, link buttons and file counts 12, the
    debug bar 11 Consolas with line height 1.3, ids in rows 11 or 12 Consolas

- Sizes and spacing that recur
  - density: dense, as in Linear: 11 to 13 px text, 13 to 16 px icons, rows 29 to 44 px
  - pane header 40 px (`PaneHeader`: 12 px sides, 1 px bottom border, title in `T.title`);
    the Tasks toolbar is 44 px
  - status bar 24 px, 10 px sides, 1 px top border; debug bar three lines of 11 px text plus 14 px
  - mode rail 48 px collapsed and 180 expanded; the width snaps at once, the labels fade in over
    90 ms; entries 44 px high; icons 20 px
  - view bar (Pull request, Changes) 34 px, 12 px sides, 1 px bottom border; buttons 26 px, icons 15
  - list rows: `HoverRow` pads 12 on the sides and 6 above and below; file rows 5 above and below,
    folder rows 6 and 3; Tasks rows are exactly 36 px (`TaskRows.rowHeight`, 14 px sides); the
    palette's rows 34 px; menu items 32 px
  - Tasks: the facets column is 220 px wide; the detail panel slides in from the right in 180 ms
    (ease-out cubic) and has a 1 px left border that turns accent while the keys act on it
  - dividers are 1 px in `border`; the resizable left pane's drag edge is 7 px wide with that line
    in the middle and the resize cursor
  - radii: 1 and 2 (priority bars, progress bars), 3 (inline code), 4 (tooltips, icon toggles, code
    blocks, hovered check rows), 5 (buttons, link chips, the project square, the branch popup), 6
    (cards, code boxes), 8 (task dialogs, the clear x), 10 (pills)
  - icons are Material icons (`Icons.*`), outlined where there is a choice, mostly 14 or 15 px in
    rows; the status ring and the priority bars of Tasks are drawn (a ring filled 0, 50 or 75 %, a
    check or a cross for Done and Dropped)
  - gaps between inline items are 4, 5, 6, 8 or 10 px; there is no named scale

- Components
  - buttons (`SmallButton`): 28 px high, 10 px sides, radius 5, a 1 px border, text 12.5, an
    optional 14 px icon
    - plain: `surface2` with a `border` outline and `text`
    - primary: an `accent` fill with `bg` text
    - danger: the plain button with red text, never filled
    - disabled: `surface` with `faint` text
    - `autofocus` gives a dialog's safe button the keyboard
  - link buttons (`LinkButton`): 12 px accent text, 4 / 2 px padding, no underline; a few plain
    `TextButton`s (All commits, Undo) and `IconButton`s keep Material's default look
  - icon toggles: a 14 px icon in a box of radius 4; on is accent on 15 % accent, off is muted
  - pills (`Pill`): 11 px, 6 / 1 px padding, radius 10; tinted (the colour on its colour at 14 %)
    or filled (`bg` text on the colour); labels use the muted tint, the requirement count the purple one
  - checkboxes are icons, not `Checkbox` widgets: the stage box is Material's check box, 16 px,
    accent when checked and muted when not; the task check marks are 17 px: open muted, `x` accent
    filled, `.` accent outline with a dot, `~` yellow, `n` faint
  - section headers: `T.section` titles in the Tasks facets (14 px sides, 16 above, 6 below) and
    above lists; the active list's title is accent; group headers in a list are `body` semibold
    on `surface` with the status icon and a `tiny` count
  - list rows: transparent at rest, `hover` under the mouse, `surface2` when selected; a current row
    (the Active Directory) keeps its own tint (`C.current`) and a 3 px accent bar on its left edge,
    and the rows without the bar pass a transparent one (`HoverRow.bar`), so the content stays lined
    up; in the Tasks facets the selected row's text turns accent while that list has the keys, the
    other rows' text is a literal `#C8CBD3`
  - hover is input-modality-aware (`ui/input_modality.dart`), the rule Zed's GPUI names and browsers
    keep by deferring `:hover` while a scroll runs: a hover look belongs to the pointer, so a key
    press hides it — and the hover-only controls inside the row with it — until the pointer moves or
    a button goes down; a row that slides under a resting mouse while the keys scroll stays plain
    instead of reading as the focused one
  - right-click menus: Material popups (`showMenu`), 32 px items with a tooltip each; the row under
    the mouse is targeted first, or the whole highlight when the row is part of it (see Add and
    Ignore and Repos)
  - side panes (Add and Ignore): a 1 px line inside a 7 px drag area with the resize cursor; at least
    280 px, at most 60 % of the window, 360 px until dragged; a double click on the edge goes back to
    360; the width and the shown view are kept in `Prefs`
  - tooltips: `surface2`, radius 4, 12 px text, after 500 ms; `verticalOffset` follows the
    Windows pointer size (`CursorBaseSize` / DPR, at least 24) so a large Accessibility pointer
    does not cover them (Settings can set a fixed distance)
  - snackbars: no `SnackBarTheme`, so they have Material's default look and not the app's colours;
    errors stay 6 s, the auto-status note 3 s (longer while the mouse is on it)
  - Log, session actions (TASK-239): an auto-Done (every box ticked) also adds the line
    `TASK-n completed` (detail: from status, automatic) with an Open button that jumps to the task;
    its Undo adds `TASK-n completion undone`; the copy button in the Log header puts the session's
    lines (all entries, oldest first) on the clipboard; session memory only, nothing is written to disk
  - dialogs: `AlertDialog` for questions and `Dialog` (`DialogFrame`) for forms, both on `surface`;
    the forms have a 1 px border and radius 8, the questions keep Material's default shape;
    buttons right-aligned, 8 px apart, the action last; red only for what discards
  - fields: filled `surface2`, 1 px `border`, accent border while focused, 10 / 8 px padding, dense;
    the clear x is a 14 px muted icon
  - scrollbars: a 6 px thumb in `border`
  - error pane: a 16 px red icon, the short text in `title`, the trace in `code` muted
  - the rail: `surface`; the selected entry has a 2 px accent bar on its left edge and `text`
    colour, the others `muted`; the keyboard cursor paints `surface2`
  - the debug bar: `surface2` with a top border, all text 11 px yellow Consolas, three items to a column
  - cursor: the pointing hand on rows, buttons, boxes and their labels, the resize cursor on the pane
    edge; disabled items keep the default (a rule in `CLAUDE.md`)
  - focus: there is no focus ring on buttons, rows or panes; a text field gets an accent border;
    the active list's title is accent; the detail panel's left edge and the rail's cursor are the
    other signs; the debug bar names the focus when it is on
  - motion: only the rail (120 ms) and the detail panel (180 ms), plus Material's own ripples and
    snackbar slides; hover changes are instant

- The diff (`ui/diff_view.dart`)
  - code in `T.code` (Consolas 12.5), no syntax colours; tabs are shown as four spaces
  - added line `#13261C` with a `#1B3A29` gutter and a green `+`; removed line `#2A1517` with a
    `#3E1D20` gutter and a red `−`; context lines have no fill and a faint blank sign
  - the number gutters are 44 px (old and new; one in each half of side by side), numbers right-aligned
    in `faint`, then an 18 px sign column, then the text
  - the hunk header: `surface2`, `@@ −a,b +c,d @@ section` in 12 px accent Consolas; the current hunk
    gets accent at 18 %; a clickable line shows the hand and a 7 % accent veil
  - side by side: two halves split by a 1 px line; a missing half is `surface` at 50 %; a 320 px
    side panel can sit beside the diff
  - long lines scroll sideways unless wrapping is on; the scroll width is the longest line times the
    width of one character
  - the file title in the header: the status icon (15 px, status colour), the path, `+n` green and
    `−n` red at 12 px

- What is echoed from Linear, GitHub Desktop and Meld
  - from Meld (merge conflicts): the three-pane view of ours, the merged result and theirs, with a
    pick of either side for each hunk; the conflict view opens from the merge button, with no dialog
  - from Linear (Tasks): dark, quiet, one accent; dense 36 px rows with a status ring, a priority
    glyph, a mono id, label pills and small progress bars; the facets on the left and the detail
    panel that slides in on the right; small muted section titles; a command palette
  - from GitHub Desktop (Pull request, Changes): a resizable left pane with the file list (folders,
    status icons, `+n −n`) and the commits under it, the diff on the right with gutters and hunk
    headers, a stage check box at the end of a file row, the branch name as a switcher, the unified
    and side by side choice
  - departures from both: dark only; a vertical rail of modes; a key for everything, with Help and
    a debug bar; the palette is its own (not copied from either app)

- Inconsistencies and loose ends found in the code
  - literals outside `ui/theme.dart`: the facet text `#C8CBD3` (`tasks_nav.dart`); 41 inline
    `fontSize:` values (11 to 19) next to the six `T` styles; 15 inline `fontFamily: mono` styles that
    repeat `T.code` with another size (11, 12); the diff's gutter, sign and hunk sizes; dialog widths
    (420, 560, 600, 620, 680)
  - mixed spacing: row side paddings of 10, 12 and 14; icon-to-text gaps of 4, 5, 6, 8, 9 and 10 px;
    eight radii (the same kind of box is 4, 5 or 6)
  - icon sizes of 12, 13, 14, 15, 16, 17 and 20 px (14 and 15 are used about equally for the same job)
  - two code boxes: `CodeBox` (Connect: `surface`, radius 6, border) and the Tasks code block
    (`surface2`, radius 4, no border)
  - dialogs have two shapes (Material's for questions, radius 8 with a border for forms); popups
    are two as well (Material's `PopupMenuButton`, and the hand-built branch picker with elevation 6)
  - snackbars and the plain `TextButton` / `IconButton` use Material's default look, so their
    hover, focus and ripple colours come from the Material scheme, not from `C`
  - the native window title is "Ops" (`windows/runner/main.cpp`) but `MaterialApp.title` is `nvimos`
  - `yellow` has four meanings: modified, in progress, connecting, and the debug bar's text
  - no visible focus on buttons and rows, and `faint` on `bg` is weak contrast for line numbers
    and disabled text
<!-- }}} -->

#### Plan

_not yet built, not normative_

<!-- {{{ style plan -->
Decisions to make and proposals, drawn from the findings above. None of it is decided.

- One source for the look
  - `ui/theme.dart` the only place with a colour, a font size, a radius or a spacing step; a widget
    names a token and has no literal (the measures of one widget, such as a column width, may stay)
  - the sizes that have no name get one (the 19 of the task title, the code and id sizes), so the
    inline sizes go away
  - one dialog shape, one popup, one code box, one snackbar theme, and a button theme that also
    covers `TextButton` and `IconButton`
  - the native window title and `MaterialApp.title` agree

- A spacing scale
  - proposal: 2, 4, 6, 8, 12, 16, 24, with 10 and 14 retired
  - proposal: radii 4 (controls, chips), 6 (cards, dialogs) and full round for pills
  - proposal: icon sizes 14, 16, 20
  - the fixed heights stay: 40 header, 36 row, 24 status bar, 48 rail

- A light theme and a switch
  - decide whether to have a light theme at all
  - if so, a setting with Dark, Light and System; System follows the OS; kept with the other small
    settings in `prefs.dart`
  - every colour becomes a pair, which the previous point makes possible; the diff's four colours
    need a light pair too
  - open: whether the app's theme and Neovim's colour scheme are linked

- Font size
  - PLAN.md already says the font size is meant to become a setting (see "Layout of the window")
  - proposal: one scale factor over the type scale and what follows from it; the diff's code size
    could be a second one
  - lists already read their row heights from the render tree, so they cope

- Contrast and focus for keyboard use
  - the app is keyboard first, so the focus must be visible: every stop in the Tab order shows
    where it is, with the accent (an outline, or the accent bar the rail and the detail panel
    already use), and the active list's selected row reads stronger than an inactive list's
  - contrast: aim at 4.5:1 for text and 3:1 for icons and boundaries, in both themes; check `faint`
    and `border` against it
  - a colour never carries a meaning alone: the diff keeps its `+` and `−`, the statuses keep their
    icon shapes

- Syntax highlighting (a separate topic, not decided; the candidate package is `re_highlight`)
  - whatever is chosen, its theme has to read on the diff's green and red fills as well as on `bg`
  - proposal: colour the code, leave the line fill alone, and keep red and green out of the token
    palette, since they mean removed and added
  - the choice follows the theme setting

- Icons
  - proposal: stay with Material icons (they are in the framework), outlined for rest and filled for
    on, and keep the drawn status ring and priority bars, for which there is no icon
  - open: whether to move to one other set later

- Density
  - proposal: today's look is the compact density and stays the default
  - open: a comfortable density, as a larger scale factor on the spacing scale, together with the
    font size setting

- What to keep
  - from Linear: calm (one accent, flat surfaces, no shadows), dense lists, status icons, pills, the
    detail panel that slides in
  - from GitHub Desktop: the resizable left pane, the diff's gutters and line fills, the stage check
    boxes, the branch switcher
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
- in a debug build, an Inspect button sits beside the bug button: it toggles Flutter's widget
  select mode (`debugShowWidgetInspectorOverrideNotifier`); a click then outlines the element under
  the pointer and names its Flutter class; the button is lit while on; release builds have no button
- the status bar and the debug bar are the window's bottom bar, so snackbars slide in above them
<!-- }}} -->

### Views (Modes)

#### Pull request ("Review")

- layout
  <!-- {{{ -->
  - three columns, left to right
    - left pane, resizable by dragging its right edge (double-click: back to automatic)
      - automatic width: the narrowest that shows all its text, between 150 and 360 px
      - Base Picker
        - base defaults to the checked-out branch (main or master only when HEAD is detached),
          head to the newest other branch
      - the actions line, between the two pickers
        - the Swap button (swaps base and head) in the label column, between the "base" and
          "head" labels
        - the merge actions in line with the fields, on the same line; more can follow
        - "merge" button: head into base, local only, nothing is pushed
          - enabled when both sides are picked, differ and the diff has files
          - refuses base = head, a base that is not a local branch and a head with nothing new
          - merging happens beside the checkout (OpenSpec change `merge-beside-checkout`; both
            backends: the relay's `nvimos/merge.lua` for Neovim, `local/merge_beside.dart` locally):
            the main checkout is never switched to another branch and never gets conflict markers
            from the merge itself (only a stash put back on top can leave some, below)
          - a clean merge, by where base is
            - base not checked out here: made without a work tree (`merge-tree`, `commit-tree`), base
              moves with `update-ref` guarded by its old commit; the folder is not touched
            - base checked out in another worktree: refused, naming it; that folder is left alone
            - base checked out here and the folder clean (no uncommitted change to a tracked file;
              with Neovim also no unsaved buffer under the repo): a plain `git merge --no-ff`
            - base checked out here and the folder not clean: made without a work tree too, then base
              moves and the folder is brought forward (`read-tree -m -u old new`), which rewrites only
              the files the merge changes; other edits stay as they are; Neovim reloads the buffers on
              merged files (`:checktime`)
            - the folder is to be brought forward but an untracked file (ignored ones too) is where the
              merge writes or removes something: refused before anything is moved, stashed or
              discarded, naming the files
            - the folder still cannot follow: base is put back, and the error says so
          - the commit: a merge commit "Merge branch 'head' into base"; made without a work tree, a
            head that already has all of base is a fast-forward instead (no merge commit)
          - no question first, unless base is checked out here and the merge changes a file I am
            editing; asked before anything moves (`merge.check`)
            - a buffer with unsaved changes on such a file refuses up front, whatever the choice:
              "lib/client.dart (buffer 7) has unsaved changes, and the merge changes it", with "Open
              in a new tab" (`:tab sbuffer 7`); the local backend has no buffers
            - uncommitted edits in such files (a file the merge renames counts under both names): a
              dialog lists them with four ways on, my other edits are left alone in every case
              - Stash, apply, pop (the default, it has Enter): stash `ops: merge <head>`, move base,
                bring the folder forward, apply on top and drop; a clash leaves conflict markers and
                keeps the stash; a base that moved meanwhile puts the stash back
              - Discard my edits (red): those files go back to the old base's text (a file it lacks
                is removed), then the folder moves
              - Move base only: base moves, the folder stays where it was; the note says so
              - Refuse (also Esc): nothing happens
          - a pre-flight `git merge-tree --write-tree` runs first, read only: with no conflict the merge
            runs as above; with one, nothing is merged and the merge waits in its worktree (below)
          - the same check runs on every load of the pair: the files that would conflict show above the
            file tree as "Conflicts (n)", kept out of the tree; a check that fails (a git error) shows
            "Conflict check failed" with its short text and Details there, and the lists stay as they are
          - done: a short note "Merged head into base" (or "no conflicts after all"); with a kept stash
            or a folder left behind, the note says that too; the lists refresh
        - the merge worktree, for a merge with conflicts
          - `%TEMP%\nvimos-ops\merge.<repo>.<branch>` (`<branch>` is head, `/` becomes `-`; the
            system's temp folder when `TEMP` is unset), one per head branch
          - made detached at base's commit with the merge in progress (`merge --no-commit --no-ff`);
            the record of a folder deleted by hand is pruned first, so Merge makes it anew
          - a merge that waits there (in progress, or committed and not yet in base) is never thrown
            away unasked: Merge shows "A merge of <head> is already waiting" with the folder and the
            resolved and unresolved files
            - Cancel (default): nothing changes
            - Start over (red): deletes the folder and starts anew; if more was resolved while the
              question was open, it asks again
            - Go on with it: opens it in the conflict view as it was left; offered only when it was
              made from the commits base and head have now
            - a relay without `merge.waiting` cannot tell, so Ops asks before every conflicted merge
          - a note names the files and the worktree, says base and the folder are as before, and has
            "open" (the first file in nvim-qt) and "throw away" (abort)
          - removed after the merge is committed, and by abort; a refused finish keeps it
        - base moved during the merge (someone committed to base meanwhile, also while a conflict was
          being resolved): nothing is saved, and Ops offers "Rebase and merge"; it does not run by
          itself
          - head not checked out: rebased in a worktree of its own (`merge.<repo>.<branch>.rebase`),
            head moves with `update-ref` guarded by its old commit; the main checkout is not touched
          - head checked out here: rebased in place, as the "rebase" button does; in another
            worktree: refused
          - a conflicting rebase is undone and names the files
          - then the merge runs again from the start, with the same choice for my edits (from the
            conflict view the old merge worktree is thrown away first)
          - from the conflict view the question names the files of the open merge that were resolved
            or changed since it was started: their content is lost
            - Cancel is the default: Enter, Space and Esc keep the merge
            - if more changes while the question is open, nothing runs and an error names it
            - when that cannot be told (a relay without `merge.work`, or a merge started without
              its record), it says so and names the conflicted files
            - the record: `merge.start` writes `ops-start` in the merge worktree's git dir, the
              hashes of the files as the merge left them
          - strong preference, decided 2026-11-15: rebase, not a second merge, so the history of base
            reads as one straight line
          - the plain `git merge` on a clean checkout has no such guard: git merges into what base is
            then
        - "merge conflict view": a third diff mode beside unified and side-by-side, in Pull request and
          Changes, opened by a Merge that found conflicts
          - the conflicted files at the left, each with "nvim" (a new nvim-qt instance on the file in
            the merge worktree, not in diff mode) and "add"; the open file's conflict hunks at the
            right, with a pick of either side per hunk (modeled on Meld)
          - add refuses a file that still has a line starting with `<<<<<<<` or `>>>>>>>`, or a
            `=======` line; the error names the file and the first marker line, and the file stays
            unresolved
          - "finish" (enabled once every file is added) completes the merge; "abort" throws it away
          - the view checks again when it opens; when the branches now merge cleanly:
            - nothing was resolved or edited in the open merge: it is removed, the merge is made
              plain and a note says the conflicts are gone
            - else (or when that cannot be told) nothing is removed and "The conflicts are gone"
              asks, naming the files
              - Cancel (default; Enter, Space, Esc): the merge stays; asked again the next time
                the view opens
              - Merge cleanly (red): merges, then deletes the open merge; a refused merge keeps it,
                and so does a file changed while the question was open
            - verify first: no unmerged path left, no conflict marker in a staged file; tests and
              analysis are optional, not a gate
            - then the commit in the merge worktree, base moves with `update-ref` guarded by the commit
              the merge started from, the folder is brought forward when base is checked out here, and
              the worktree is removed
            - finish asks the same questions as Merge (unsaved buffer, my edits in the merged files); a
              refusal keeps the worktree, a retry reuses its merge commit
            - done: a short note "Merged head into base"
          - the pre-flight runs again when the view opens: a conflict that is gone throws the worktree
            away, merges plainly and says so
          - where it falls short of these rules (found 2026-11-30, in the code and with probes of the
            relay; not decided, not fixed)
            - with Neovim, until the relay has the fix: an untracked file where the merge adds one, or
              my edit in a file the merge renames, is not seen by the check: base moves, then
              `read-tree` refuses and the folder stays behind
            - finishing a conflicted merge does not look for base in another worktree: it moves base
              and leaves that folder stale
            - a pick rewrites a CRLF file with LF endings
            - with Neovim, a merge into a base that is not checked out refuses on any unsaved buffer
              under the repo
          - open point, decided for now: the outcome is a merge on main. Concern: a mistake in the
            resolution lands on main as-is, and main may be left broken. Two alternatives to weigh later:
            1. an extra commit on the branch being merged: produce the resolution as a diff, commit it
               on head, merge that, so the resolution is reviewable on the PR
            2. produce the resolution as a diff, apply it to head, and reset base to the state it had
               before the merge started, so main is untouched until a clean result is known
        - "rebase" button, 8 px right of "merge": head's commits replayed on top of base, local only
          - enabled when both sides are picked and differ; no question first
          - with Neovim, head is checked out first when it is not the current branch; unsaved buffers
            and uncommitted changes to tracked files refuse, and head must be a local branch
          - a conflict is undone (`rebase --abort`) and the error names the files
          - the local backend rebases only the checked-out branch; another head is refused, and a
            conflict's error does not name the files
          - always answers with a short note: "Rebased head onto base", or "head is already on top
            of base" when there was nothing to replay; the lists refresh
      - Head Picker
        - each picker leaves out the branch the other one has: no `main` in the head list while
          the base is `main`, and the other way round (the same on both sides is an empty diff)
        - a revision typed by hand (`HEAD~2`) is still taken, whatever the other picker has
        - a branch already merged into base is struck through and muted in the head list, with the
          tooltip "already merged into base"; it can still be picked (a first try, TASK-227)
          - merged: all its commits are in base (`for-each-ref --merged`); base itself and a branch
            at base's tip are not marked; a backend without the call marks nothing
      - Files Changed
      - Commits list
    - main pane, takes the remaining width (diff view)
      - header: status icon, file path (old → new for renames), +/− of the file
      - unified diff of the selected file below it, scrolls
      - or a centered message instead: an error, "Pick two different branches.",
        "Loading…", "No changes between these branches.", "Pick a file."
  - thin dividers between the columns and between the left pane's sections
  <!-- }}} -->

- base and head pickers
  <!-- {{{ -->
  - commit/branch list that is used by git to show the diffs, the  `base..head` parameter
  - lists the local branches; any revision git accepts can also be typed:
    a sha, a tag, `HEAD~3`
  - a Tags button on the view bar, after Unified, Split and Merge and set apart from them (Pull
    request only), adds the tags to both lists; off at the start, not saved
    - tags follow the branches, newest first, with a tag icon
    - the default base and head stay branches
    - switching it off keeps a picked tag
    - a relay without `git.tags` lists none
  - the list is filterable. when only one item is left by filter, it is automatically selected and the focus moves to the next picker
  - the list of all branches drops down when the field is clicked (a click again closes it), and
    when the user starts typing, where it shows the matches; it does not open when the keys land
    in the field (Tab, `i`, `gi`, `2gi`, Ctrl+Up)
  - Enter in a field that was not typed in keeps its value and moves on
  - when both pickers are selected, we show the diff view
  <!-- }}} -->


- commits
  - the list of commits appears below the list of files <!-- {{{ -->
  - the list of commits is collapsible
    - the header of the commits, remains visible
    - clicking on it either collapses or expands the list of commits
  - a COMMITS section in the left pane, below FILES CHANGED
    - today: above FILES CHANGED, right under the pickers
  - the header shows the count and a small spinner while loading
  - the commits of `base..head`: what head has that base doesn't, newest first,
  - one row per commit: short sha in faint mono, then the subject, cut off with an ellipsis
    - this text is selectable
  - hovering a row shows short sha, author and age ("3h ago", "2d ago")
  - the commit marks (OpenSpec change `ops-pr-task-jump`, `state/review_marks.dart`)
    - a row under the view bar, "Commits", has every task and proposal id the commits of
      `base..head` name, the newest commit's first; without any there is no row
    - it is one line by default: names that fit show beside the label; when they do not, the label
      reads "Commits…" and a click expands the row to wrap every name (a second click folds it
      back); the label has the pointer, a tooltip and the toggle's action
    - a commit's row ends with its own ids, smaller, in at most 130 px; long ids are cut short
    - a click opens the task or proposal in Tasks (also one the project filter hides); Back returns
    - an id this repository does not have is plain text
    - the banner of a review opened from a task stays, also when the commits name another task
    - a relay whose `git.log` has no `message` shows none
  - at most 6 items/rows tall, scrolls beyond that
    - if the file list and commits are competing for vertical space the list of commits only shows 3 items and remains scrollable
  - clicking a row narrows the file tree and the diff to that one commit;
    clicking it again or Esc returns to the full `base..head` range
    - today rows don't react to clicks
  - reloaded together with the diff when a picker changes or git state changes.
  <!-- }}} -->

- file and directory tree
  - file tree of the changed files with +/- counts
  - each file has a status mark before its name, the symbols and colors oil-git.nvim draws in Oil:
    `+` added (green), `~` modified (yellow), `->` renamed (purple), `D` deleted (red), `!` conflict
    (orange), `?` untracked (blue)
  - the plain arrow cursor over file rows (a click on a file is obvious); folder rows show the pointer
  - the wheel steps the selected file after a middle click or with Shift (`FileTree.onStep`)
  - a button in its header expands / collapses all dirs;
    the current file's dir stays expanded up to the relevant level

- the commits and files/dirs panels should have a button to make them the "dominant item"
  - when dominant they take as much space as they can vertically, but not forcing the other elements out completely
    - the other list gets at most 6 rows, or 3 when the dominant one would not fit
  - the dominant choice and the collapsed state last for the session; every start begins with files dominant
- both lists behave alike, and so do STAGED and CHANGES in the Changes mode
  (`ListPair`, `lib/ui/list_pair_view.dart`):
  - a click on the header folds or unfolds the list; the header stays
  - a folded dominant list hands the room to the other one
  - file trees have the expand / collapse all folders button

- diff views (next main panel)
  <!-- {{{ -->
  - switching view keeps the active file and shows it after switching
  - both view have a row of actions or toggles at the top
    - toggle line wrapping (`zw`)
    - toggle the hunk headers (the `#` button, `zh`)
    - both choices are kept between runs (`%APPDATA%/nvimos/state.json`) and shared by Pull request and Changes
  - switching views: a view bar above all the panes of Pull request and Changes has one button per
    view, Unified, Split (side by side) and Merge (the merge conflict view; dimmed unless a merge with
    conflicts is open); `v` toggles Unified and Split, `Z` steps Unified → Split → Merge
  - unified diff of the selected file, like GitHub's "Files changed" tab; side-by-side pairs each run
    of deletions with the run of additions after it
  - syntax colors (`ui/syntax.dart`)
    - the language comes from the file name: 21 languages, other files stay plain
    - each hunk is colored as a whole, once for its old side and once for its new side, so a comment
      or string over several lines is right; a hunk with a line over 1000 characters stays plain
    - the colors are highlight.js's ir-black theme, the closest bundled one to the Neovim
      colorscheme (lunaperche)
  - how changed lines look
    - the line numbers on the left stay neutral; only the sign and the code have the add or delete color
    - a run of changed lines of one kind is one blob: the color is soft (60 %), fades in at the top
      edge of the first line and out at the bottom edge of the last, fades in at the left edge and
      tapers off over the right part of the line, so the empty space on the right looks like the
      background
    - where a run of deletions meets a run of additions the two blend into each other at the line
      between them, with no gap showing the background
    - only the first line of a run has the `+` / `−` sign; its line numbers are in the sign's color
      (a paler green for added lines), the numbers of the lines below are neutral
  - the header of a hunk is quiet: where it is ("Lines 120–134", "Line 120", "after line 120"), how
    much it changes (`+4 −2`, in a dimmed accent color) and what it is in ("in <section>", faint),
    on a faint strip that fades to the right; the current hunk (`]c` / `[c`) is tinted and has an
    accent edge
    - the hunk headers can be hidden (`zh`): their rows then take no room, the code runs on
  - in Changes, the sign of a changed block is a hidden button: it looks like plain text, shows the
    pointer and a tooltip ("Stage hunk" / "Unstage hunk") and does what the header's button does
  <!-- }}} -->
- Click a file or hunk line: Neovim opens that line in the current buffer
  - head checked out: the working tree file
  - head not checked out: a read-only copy of the file at head (deleted lines: at the merge base)
  - the current buffer has unsaved changes: open in a new window instead


#### Changes ("WIP")

staged and unstaged files with checkboxes, the selected file's hunks with stage,
unstage and discard buttons, commit message and Commit button. Click a line: Neovim opens it.

- discard asks first, and acts on exactly what the question named
  - the file or hunk is taken when the question is asked; if it changed or went away meanwhile,
    nothing is discarded and an error says so
  - the question for an untracked file says the whole file is deleted

- the branch switcher heads the left pane, in place of the branch's name
  - the same field as the base and head pickers of Pull request (`BranchPicker`: a click on it opens the
    list of all branches, a click again closes it, typing filters), but it is a separate widget with its
    own state: picking here never changes the pickers there
  - the list works as an autocomplete drop-down, in all three pickers
    - Down in the field goes to the list's top item, opening the list if it is closed; Down / Up
      step through the items
    - the item the keyboard is on is highlighted; the list stays filtered on what was typed
    - Up from the first item returns to the field; Escape closes the list; Enter or Space picks the
      highlighted item; a letter in the list goes back to the field and replaces its text
  - `C` (Shift+C) from anywhere, Help included (so a capital C cannot start a search there; typing in
    a text field, Help's search too, still types it), switches to Changes, focuses the field and opens
    the list, as a click would; `gi` in Changes focuses the field without opening the list, as in Pull request
  - after a pick, a Cancel in the checkout modal or a failed checkout, the keyboard is on the Changes list
  - it only takes a listed local branch (no sha or tag); Enter or a click on a branch checks it out,
    typing alone never does (no pick after a pause, unlike the pickers)
  - uncommitted changes to tracked files would be overwritten: a modal lists those files first, before
    anything happens
    - below them, the untracked files (ignored ones too, also those differing only in case on
      Windows) that the target has: Checkout and discard writes over or removes them, and a stash
      does not keep them; other untracked files stay and are not listed
      - if one appears while the question is open, the discard does not run and an error names it
      - when they cannot be listed (a relay without `git.checkout_overwrites`), the modal says so
      - ignored ones are marked "ignored": git writes over those without a word, so Stash and
        checkout loses them too, which the modal says; one appearing meanwhile stops that as well
    - with no tracked file changed, ignored files here that the target has are still asked about
      ("Switch to <branch>?", naming them): Cancel (default) or "Switch and overwrite" (red); a
      relay that cannot list them is asked every time, saying it could not check
    - this holds for every switch: a local branch, a remote one detached or tracked
    - Cancel is the default button: Enter and Space (and Esc) leave everything as it is
    - Stash and checkout: stashes the changes (`nvimos: before switching to <branch>`), then switches;
      when the switch fails the stash is put back
    - Checkout and discard (red): throws the changes away; reached only by navigating to it or clicking it
    - unsaved buffers in Neovim always refuse the checkout
    - nothing in the way: the branch is checked out at once, without a modal
  - the backend does the work (`git.checkout(branch, how)`, `how` = `stash` or `force`)
- Fast-forward (the bar of Changes and Pull request, for a branch behind its upstream)
  - a branch that is not checked out just moves: no file is touched, nothing is asked
  - the checked-out branch with uncommitted changes: the modal of a switch ("Stash and
    fast-forward", "Fast-forward and discard"), listing the untracked files the upstream has too
  - with none, but ignored files here that the upstream has: "Fast-forward <branch>?" names them
    - Cancel (default; Enter, Space, Esc): the branch stays where it was
    - Fast-forward and overwrite (red): their content here is lost
    - an untracked file that is not ignored needs no question: git itself refuses
  - a file that appears while a question is open stops it, and an error names it
  - a relay that cannot list them: asked every time, saying it could not check
- each file row of CHANGES has an "add" button at its right end (tooltip "Stage current file"), each
  file row of STAGED a checked box ("Unstage current file"): a click moves the file to the other
  list at once
  - the "add" button shows only while the mouse is over its row (always where there is no mouse,
    on Android and iOS); the checked box always shows; the space stays, so rows line up
  - each folder row has the same button ("Stage folder" / "Unstage folder"): a click stages
    (unstages) the files directly in that folder; files of subfolders have their own folder rows
  - when the selected file moves (its button, its folder's, Stage / Unstage all, `t`, Space or
    `u` on a whole file), the selection stays in the list it left: the next file in the order shown, or the one
    above when it was the last; the diff shows that file and the keyboard stays on that list
    (TASK-246)
    - the list is empty after the move: the selection follows the file to the other list
    - moving a file that is not selected leaves the selection where it is
- when STAGED has nothing left (Unstage all, the last file unstaged, a commit) and had the most-room
  flag, the flag goes to CHANGES, which unfolds
- selecting a file shows its diff with the step, as text thrown on the screen (TASK-264)
  - the diffs are kept in memory: each side's tracked files are read in one go (one `git diff`,
    one `git diff --cached`) after a status change, and a step to one of them draws at once, with
    no request and no wait
  - an untracked file's diff is read from the file itself (no git), and the files around the
    cursor are read ahead, three on each side, the way it moves first
  - a file the memory lacks (a rename, an unmerged file, one not read ahead yet) is asked for on its
    own: at once after a rest, else when the selection has rested 120 ms, so holding an arrow key
    asks only for where it stops; until it comes, the previous diff stays, dimmed, and its
    buttons do nothing
  - what goes stale is forgotten: an edit in a file drops its diffs, the index or a ref moving, an
    action, `r` or another repository drop them all
  - a step inside a list redraws the two rows whose highlight changes and the diff, not the lists
  - a refresh that returns for a file or side no longer selected does not paint it
- the commit message field has two buttons at its right end
  - an X that clears it, shown while there is text
  - a button for a large window ("Edit the message in a larger window"): a modal, about 60 % of the
    window, with the message above git's commented instructions and file lists (what `git commit`
    shows in Neovim: branch, "Changes to be committed", "Changes not staged for commit",
    "Untracked files"); "Use message" or Ctrl+Enter puts the message back without the `#` lines,
    Cancel or Esc leaves the field as it was; it does not commit
- STAGED over CHANGES behave like the Pull request files and commits: foldable headers,
  the most-room button (CHANGES have it at start), expand / collapse all folders (zR / zM)
- CONFLICTS, between the branch switcher and STAGED: the files git marks unmerged in this checkout
  (a merge or rebase run in a terminal stopped on conflicts); no branch is picked for it
  - hidden when there are none; they are not in STAGED or CHANGES then
  - a list like the others for the keys (motion order: branch switcher, CONFLICTS, STAGED,
    CHANGES, commit message); a click selects a file and shows its diff
  - stage, unstage and discard (keys, hunks, Stage all) skip them: resolve the file, then mark it
    resolved with git add; each row's tooltip says so
- unified and side-by-side diffs, like the Pull request mode
  - the view bar above all the panes has a button per view: Unified, Split (side by side) and
    Merge (dimmed unless a merge with conflicts is open); `v` toggles Unified and Split, `Z` steps
    through all three
  - one choice for both modes (and the line-wrapping toggle, `zw`)
- the left pane is resizable, like in Pull request
  - drag its right edge with the mouse; double-click the edge for the automatic width
  - automatic width: the narrowest that shows all file, folder and header text and the commit
    button, between 280 and 384 px; dragging is limited to 70 % of the window
- the files are listed, and walked by the keys, in the order the tree shows them: files of the top
  folder first, then the folders, each sorted by path (not git's status order)
- panes: the branch switcher, STAGED, CHANGES, the diff (and the commit message for Tab)
  - the branch switcher is the first stop of the left column: Tab, Ctrl+Up / Ctrl+Down and Up past the
    first file reach it (the field is focused, its list stays closed), Down or Tab leave it for the
    first list, Left at the start of its text goes to the rail; Up never goes past it
  - Right (l): from a list to the diff; Left (h): from the diff back to the list it came from
  - Up / Down (j / k): the previous / next file of the active list, in the order shown (top-level
    files, then folders); in the diff they scroll it 3 lines at a time, with Shift 10 (]c / [c still jump hunks)
  - past the last item, Down goes to the pane visually below (STAGED to CHANGES, CHANGES to the
    commit message); past the first, Up goes to the one above; never to the diff
  - Left (h, a) from a list, with no pane to its left, gives the keyboard to the mode rail
    - Tab and Shift+Tab visit the rail as one stop, before the first and after the last stop
    - in the rail, Up / Down (k, j, w, s) move a cursor over the modes, which starts on the current
      mode; Enter, Right (l, d) or Space switches to it and goes into it; Esc goes back
  - moving up into a list from a pane below it selects the lowest visible item, not the first or
    last one (COMMITS up to FILES CHANGED, CHANGES up to STAGED, the message up to CHANGES)
  - Tasks has three panes: the Facets (Inbox, task views, sources, labels: the ways to narrow the list), the list and the
    detail of the current task; Left and Right (h, l, a, d) go between them, the Facets' Left
    goes to the rail
    - the mouse wheel over the Facets scrolls the pane; a middle click on it switches the wheel to
      stepping through the entries like Up / Down (a thin accent line at the pane's bottom edge shows
      it), and a middle click again switches back (on the user's setup the middle button arrives as
      Shift+Insert, so that key over the pane toggles too: a local exception marked in
      `wheel_mode.dart`)
    - the wheel mode steps one entry a notch; Shift + the wheel steps Settings' wheel step (5) in
      either mode
    - the task list does the same, stepping the current task (`WheelMode`, `ui/wheel_mode.dart`)
      - there is one current row: a click, Up / Down, `j` / `k` and a wheel step all set it
        (`TaskBrowser.select(key, row:)`), and the next step goes on from that row, in the order the list
        shows, group headers skipped, as with `j` / `k`
      - an item that shows in two groups (grouped by label) is lit on the clicked row only, never on both;
        a click on its other row moves the highlight, a click on the open row closes it
      - the plain wheel (scroll mode) scrolls and leaves the selection alone
    - so do the file lists (Changes: STAGED and CHANGES; Pull request: FILES CHANGED) and the
      commit list: the wheel steps the selected file or commit, staying inside the list (`FileTree.onStep`)
    - Up / Down in the Facets make the next entry the current view
    - Right from the list goes to the current task's detail; there the direction keys move from
      element to element (buttons, fields, rows), not by lines; Left past the leftmost element
      goes back to the list; Tab visits the elements in order and on to the rail; Esc closes it
  - one special case for the user's layout: the key where D is on QWERTY is Right whatever letter
    it types (found by its scan code); no other key is matched by position
  - the arrow keys, h j k l and W A S D do the same (Tasks and Repos have no panes: only
    w / s there); the commands that had `s` and `a` moved: stage is Space or `t` in Changes, status is `t`
    and the project scope Shift+A in Tasks
  - the file and commit lists scroll to keep the selected row in view
  - Tab / Shift+Tab: branch switcher, STAGED, CHANGES, commit message, diff, wrapping round
  - an arrow key in the commit message steps out of it when it could not move the caret: Up on the
    first line (to the list above), Left at the start of the text (to the rail), and in an empty
    message also Right (to the diff); otherwise arrows move the cursor, letters type
  - entering a list selects its first file unless one of its files is selected
  - the active list has its title lit


#### Tasks mode ("Project manager")

A Linear-style workspace for the repo's OpenSpec and Backlog.md files:
sidebar, issue list, detail panel from the right, inbox with
"Needs attention", requirement cards with Added/Modified/Removed pills,
no raw Markdown,
keyboard J/K/Enter/Esc/C and /.

- `tasks/parse.dart`, `tasks/markdown.dart`: pure Dart parsers with unit tests: Backlog.md task
  (YAML header, sections, checklists), OpenSpec change (proposal, tasks.md Build/Verify, design,
  spec deltas split on ADDED/MODIFIED/REMOVED/RENAMED), living spec, legacy notes, `index.tsv`.
- `tasks/workspace.dart`: loads the `backlog/`, `openspec/` and `legacy/` files through the
  backend's `files.*` (unsaved Neovim edits show too), links tasks and changes, and keeps them in
  memory (OpenSpec change `ops-tasks-incremental-reload`)
  - the backend's planning watcher names the files that changed (`RepoBackend.planningChanges`):
    the local backend's `PlanningWatcher` on the planning folder `.nvimos` names (outside the repo
    too), the relay's libuv watcher for Neovim; only those files are read and parsed again
  - an index or ref change reads no planning file: it refreshes the branches and the commits-ahead
    counts and runs the stat check, which reads only files whose mtime moved (a lost watcher
    event); the stat check also runs every 5 minutes
  - a full load on opening a repo or connecting, a moved tracking folder, a watcher that can't say
    what changed, and `r` or the refresh button by the project name
  - a facet switch or a filter keystroke filters what is in memory and reads no file
- Commit marks (`tasks/commit_marks.dart`, OpenSpec change `ops-commit-task-marks`): a commit says
  which task and proposal it belongs to, in its message, in any repository
  - the trailers `Task: TASK-17` and `Proposal: invoice-schema`, in the last paragraph of the
    message; when there is one, the hash tokens of its kind don't count
  - a hash token, `#TASK-17` or `#invoice-schema`: exactly the id of a task or proposal loaded
    here, ignoring case; a bare `#17` is a GitHub issue, never TASK-17
  - an id that is not loaded here matches nothing; from a trailer it is kept as unresolved
  - a task's branch: the one linked by hand, else the one whose commits (those the default branch
    has not) name the task, else the name rule (`task-17` or its change's id in the branch name)
    - several branches name it: the name rule picks among them, else there is no single branch
    - a stacked branch has the commits of the branch under it too, so both name its task
  - `RepoBackend.branchMessages` reads the messages of all local branches in one git call, at most
    5000 commits; only when a branch tip moved, beside the load, not in it (`tasks.marks`)
  - a message is parsed once; a planning change, an index change or a selection reads nothing
  - a relay without `git.branch_messages` gives no marks: the hand link and the name rule work
- The Pull request button on a task and on a proposal (OpenSpec change `ops-pr-task-jump`) opens
  the review of its branch against the default branch; Back returns to the item
  - a task: the branch linked by hand, else every branch whose commits name it, else the name rule's
  - a proposal: its task's hand link, else the branches whose commits name the proposal, then its
    task's; without a task, those, else the branch with its id in the name
  - one branch opens at once, several are a menu in that order, none means no button
  - Review stays beside the linked branch; a proposal without a task is reviewed without the banner
- Changes and tasks: a change starts on its own, not from a task
  - a new change's proposal names no task; its Status line is just `Status: To Do`
  - a change can spawn tasks, and each names its change (`Change:`); the link goes from task to change
  - no task is filed first just to give a change a number
  - older changes that name a task (`Status: X (backlog TASK-n)`) still link both ways
  - the planning repo still says otherwise (`nvimos-meta`: `openspec/config.yaml`, `README.md`,
    `openspec/specs/planning/spec.md`); this rule wins
- `tasks/edits.dart`: line-level edits (status in YAML header, checkbox toggle, Status line in
  proposal) sent as `files.set_lines`; each refuses if the line changed meanwhile.
- the detail panel's text is selectable: one selection over the whole panel (title, proposal, task
  text, raw file), copied with Ctrl+C; a click in the text is not a Tab stop
- Checkboxes in the detail panel
  - the box and the text next to it are one target: the pointer cursor and a hover background show it
  - a left click ticks an open box and clears any other mark
  - Ctrl+click or a right click steps the mark round the order of the Neovim tilde plugin
    (`genja/ext/tilde.lua`): open, `x`, `.`, `~`, `n`, and open again
  - icons: `x` a ticked box (counts as done), `.` a box with a dot (in progress), `~` a box with a
    dash (partly done), `n` a crossed box, dimmed (will not do); only `x` counts as done
- A checklist item is more than its first line (TASK-141, `tasks/markdown.dart`)
  - its topic is the first line, which holds the mark, plus the lines wrapped under it, shown as one
    paragraph; a blank line, a list marker, a fence or a heading ends the topic
  - every line indented deeper than the first one belongs to the item, blank lines between them, and
    the whole of a fenced block that starts there; the first line that is not indented deeper ends it
    (an unindented wrapped line is not part of the item)
  - what stands under the topic shows under it, in order: bullets, numbered steps with their numbers,
    paragraphs, fenced code, nested checkboxes
  - a numbered list needs a blank line before it, or starts at 1; else a wrapped line that begins
    with "2027. " stays text
  - a nested checkbox is an item of its own: it ticks by itself, and the topic does not follow its
    children nor they the topic
  - the progress count and the auto status take every checkbox, nested ones too
  - a tick rewrites the one line that holds the mark, however long the item is
  - the check groups of a change's `tasks.md` are its `##` sections (`## 1. Build`, `## 2. Verify`);
    a file written as one flat list, with no `##` above its boxes, keeps them all under one
    `Checks` group, so the detail panel never hides a box
  - the parser is the line scan, extended; not a Markdown parser (tree-sitter or a package)
    - every edit goes by a line number and checks that line's text; the scan has both for free,
      while Dart's `markdown` package gives no source positions
    - tree-sitter is a native library per platform behind FFI: another slow native build (as PDFium
      is) and a release step, to read a handful of constructs in files we write ourselves
    - cost stays small and under our control: one pass per section and nesting level, patterns built
      once, the result kept on the model object (`late final`)
    - to look at again when the planning files need real Markdown (tables, reference links, lazy
      continuation lines)
- Ticking the last open box moves the task on by itself (`tasks/auto_status.dart`)
  - every build step ticked (Acceptance Criteria, or a change's Build), hand checks left: Needs Test
  - every box ticked, Verify too: Done
  - only from To Do, In Progress or Needs Test; never out of Done or Dropped, never on unticking
  - a tick in a change's `tasks.md` moves its task, and the proposal's Status line and `index.tsv` with it
  - a snackbar says so ("TASK-17 is Done now"), with Undo
    - it goes away after 3 seconds
    - while the mouse is over it, it stays, and goes when the mouse leaves (`HoverDismiss`)
- archiving a change (`Workspace.archive`): `openspec archive` when the CLI is installed,
  else merge its deltas into the living spec (`tasks/archive.dart`) and move the folder
  as `files.move`, marking Done only after that move (a failed write or move leaves the files as they were);
  new tasks and promoted legacy notes are written as `files.create`.
  - in local mode the move waits until none of the app's own reads or writes holds a planning file
    (`MoveLock`): Windows refuses to rename a folder with an open file in it
  - closing the local backend stops its planning reads and waits for them, so no file stays open
- UI: sidebar (Inbox, Deadlines, Tasks, Changes, Specs, Legacy, Milestones), list with grouping,
  detail panel.
- The list header (`TaskListHeader`): the title and count on the left, the filter and the view's own
  buttons against the right edge with a margin, in every view
  - the task list: "Group by" menu, then the sort buttons
  - the Changes list: "New change", then the sort buttons
- Sorting (`tasks/sorter.dart`, `SortButtons`): the list is sorted, two buttons control it
  - the direction button comes first: an up arrow for ascending, a down arrow for descending, a click reverses
  - the mode button follows: its icon is the current mode, a click goes to the next mode, round and round
  - a lowercase one-word label beside the icon names the mode; a click on the label is a click on the button,
    and the button keeps one width whichever word shows, so nothing beside it moves
  - hovering the mode button shows its full name in a tooltip (by name, by modification time, by creation
    time, by length of the title)
  - tasks cycle name, modified, created, length; Changes cycle id, name, modified, length
  - the default is modification time, newest first (descending)
  - the order holds inside each group, whatever the grouping; equal keys keep their order
- Column labels (`ListColumns`, `listColumns` in `ui/tasks/rows.dart`; TASK-265): a thin row of labels
  between the header and the list, each over the cells it names; no dividers, the rows look as before
  - Tasks: Pri, ID, St, Title, Checks; Changes: St, Title, Task, Archived, Checks; Inbox: ID, Title,
    Reason; Specs: Requirement, Scenarios, Changes; Legacy: Done, Text, Section; Milestones:
    Milestone, Date, Changes, Done
  - a click on a label sorts by that column, ascending first; a click on the same label reverses;
    the sorted label is bold with its arrow; a short label's tooltip names the column
  - the columns a narrow row drops lose their label too; cells that had no fixed width (the task and
    date of a change, the counts of a spec, a milestone's date, count and progress) have one now
  - the label's sort is the list's sorter: the sort buttons show it (its word), and their cycle
    passes the column-only modes by
  - Inbox, Specs, Legacy and Milestones had no sorting: they start "as listed" (the order they had)
  - creation time reads `created_date`; when over 80% of the tasks (from 5 tasks up) share one value it is
    not trusted: the order uses a date found inside the task instead (a label `created:YYYY-MM-DD`, else
    `created_at` or `created` in the header; how it is recorded is not settled), and the tooltip says the
    creation time is suspicious
  - any list can have the buttons: give it a `Sorter` and one `SortButtons`
- Milestones hold changes (`tasks/milestones.dart`)
  - the milestones are Backlog.md's own milestone files; Ops reads them and creates them
    - `backlog/milestones/m-<N> - <title>.md`, completed (archived) ones in
      `backlog/archive/milestones/`, in the format Backlog.md writes: front matter `id: m-<N>`,
      `title: "<title>"`, `due_date: "YYYY-MM-DD"` (only when set), then `## Description`
    - the file name: the title lowercased, whitespace to hyphens, `<>:"/\|?*` removed, at most 50
      characters; the next id is one above the highest in both folders, `m-0` first
    - the due date is the milestone's date; a completed one is not offered in the menus
    - the deprecated `milestones:` list of `config.yml` and a root `milestones.md` are not read
  - a change is planned by hand, archived or not, with one owner so two files never disagree
    - a change with a task: the task's `milestone:` (Backlog.md's field, the name); a `Milestone:`
      line in its proposal is ignored
    - a change without a task: the `Milestone: <name>` line of its `proposal.md`, right under
      `Status:`; without a Status line a paragraph of its own under the `# title` (one blank line
      before and after, not doubled)
  - the name and the id of the milestone file, both always (a decision: Backlog.md's `milestone:`
    is a free string, and whether its CLI writes the id or the title there is not documented)
    - a task: `milestone: <title>` and `milestone_id: m-<N>` next to it; a proposal:
      `Milestone: <title>` and `Milestone-Id: m-<N>` right under it; no id for a name without a file
    - `milestone_id` / `Milestone-Id` are Ops keys Backlog.md doesn't know: its CLI may drop them
      when it rewrites a task, and the name is the fallback; a `milestone:` that holds an id
      (`m-3`) resolves too
    - read: by the id first when it names a milestone file, else the name matched against the ids
      (`m-3`), then the titles, ignoring case
    - a renamed milestone still resolves by its id; when the two disagree the id wins, and the next
      edit of that task (any edit) writes the current title into `milestone:`; the same for a
      proposal without a task: any edit of the change through Ops (its proposal, a box in its
      `tasks.md`) writes the current title into `Milestone:`; reading never rewrites a file
  - assigned in the app (`Workspace.setTaskMilestone` / `setChangeMilestone`, optimistic)
    - the task's detail: a Milestone menu under Status and Priority (No milestone, the
      milestones, New milestone… with a name and an optional due date, YYYY-MM-DD)
    - New milestone… creates the Backlog.md milestone file (`Workspace.createMilestone`, in memory
      at once, then written) and plans the task for it; a title that has a file already makes none
    - the menu lists the milestone files not completed, and the names tasks and proposals use
      without a file
    - a change's detail: the same menu; it writes the task's field when the change has a task,
      and its tooltip says which file it writes
    - the Milestones view: a change's right-click menu, Move to each milestone, none, or a new one;
      a task line's right-click menu the same, for its `milestone:` field
  - else, archived: the first dated milestone closing on or after its archive date
  - else: Next, the open one
  - without milestone files the archive months stand in, one milestone per month
  - a planned name without a file is a milestone of its own, listed under Planned with Next;
    `2027 Q1`, `2027-03` or `2027` give its closing date
  - a milestone's detail: its due date, completed state, description and file, then its changes
  - every task planned for the milestone (its `milestone:` field) is listed too, not only the one
    task a proposal's Status line names (2026-12-04: TASK-245 shared `ops-polish-2026` and never
    showed)
    - under its proposal: the change it names (`Part of the OpenSpec change `<id>`` or
      `Change: `openspec/changes/<id>/``), else the change whose Status line names it; a
      proposal planned for another milestone is shown dimmed, as the heading of its tasks here
    - tasks with no proposal last, under "Tasks without a proposal"
    - a Done or archived task (and a dropped one) dimmed; a click opens the task
    - the list row counts tasks beside changes, its progress covers both; the detail adds Tasks
      and Task progress
- Deadlines (OpenSpec change `ops-deadlines`; a first version, to be fine-tuned after use)
  - recorded as a day, `YYYY-MM-DD`, with no time
    - a task: `due_date: 'YYYY-MM-DD'` in its front matter
    - a proposal: a `Due: YYYY-MM-DD` line in its header (above the first `##`)
    - a milestone: its file's `due_date`
    - any other value stays in the file, is not a deadline, and the detail says `not a date: …`
  - the Facets entry Deadlines, under Inbox, counts what is overdue or due within 7 days
  - its list: everything open with a date, soonest first, under Overdue, Today, Next 7 days, Next 30
    days and Later; an empty group is not shown
    - not listed: Done, Dropped and archived tasks; archived proposals and those whose status is Done
      or Dropped; completed milestones
    - tasks and proposals follow the project filter; milestones always show
    - a proposal and its task each have their own date; none is inherited
    - columns: the kind's icon, ID, Title, Due; the filter, the keys and the detail as in the other lists
    - with nothing dated, it says how to set a date
  - the date also shows on a task's or proposal's row in Inbox, the task views and Changes
    - red for today and overdue, orange within 7 days, grey later and for finished work
    - the tooltip: the full date and the distance (`24 January 2027, in 47 days`)
  - a Due menu in the detail of a task and of a proposal: Today, Tomorrow, In a week, End of month,
    Pick a date… (typed as YYYY-MM-DD), No date
    - it writes that one line (`Workspace.setTaskDue` / `setChangeDue`, optimistic), refused when the
      file changed meanwhile; a new `Due:` goes above `Status:`
    - no key yet
  - "today" is the machine's local day, looked at once a minute, so it is right after midnight
- Facets labels: collapsed at first under a LABELS header that shows how many there are
  - the chevron expands and collapses the list
  - a click on the title sorts them by name or by number of tasks (most first); the header says which
- Detail panel header: Open in Neovim, widen, close
  - widen makes the panel twice as wide (at most the list's width) and lays it over the list,
    for long text; the list keeps its width underneath
  - the same button narrows it again; the width stays while you move between items
- Planning folder: the repo root, or the folder a `.nvimos` file at the repo root names
  - `.nvimos` holds `key = value` lines, `#` comments:
    `tracking = ../nvimos-meta` (`~`, absolute, or relative to the repo root) and `project = frontend`
  - the backend's `tracking.lua` reads it; `files.*`, the CLI and the planning watcher work in that folder
  - no `.nvimos`, or its folder is missing: the repo root, as before
  - Open in Neovim opens the file by its absolute path when the folder is outside the repo
- Project filter: several repos (the nvim config, the backend, this app) share one planning folder
  - a task belongs to the project when it has the project's label,
    or none of the labels listed as `projects: [...]` in `backlog/config.yml` (shared)
  - a change goes with its task; a change without a task, the specs and legacy notes always show
  - on by default when `.nvimos` names a project; `a` or the pill in the Facets shows every project's tasks
  - the Facets header says "from <folder>" when the planning folder is outside the repo
  - new tasks get the project label; task numbers count every project's tasks, so they don't collide

#### Add and Ignore mode

<!-- {{{ -->
- the whole-file triage list from Purrage: one row per changed or untracked path, in sections
  (conflicts, staged, changed, untracked); Changes stays the diff and hunk mode
- rows follow Purrage's Changes list: the change's letter, the folder right-aligned in monospace
  `muted` with its trailing slash, the row's buttons, then the base name
  - a folder too long for its column (a wide side pane) loses its start, not its end:
    `…ui/widgets/`, so the part next to the base name stays (`fitTail`, `path_cells.dart`)
  - the buttons sit in a fixed 63 px slot and are always there — add (`+`) or untrack (`−`), then the
    eye that ignores the row (`I`): the literal path into the project `.gitignore`, and for a tracked
    row `git rm --cached` as well, since a rule alone does not untrack (the file stays on disk; the
    row leaves the list as a staged deletion until that commit) — so the name column is the same on
    every row; there are no hover-only buttons
    - a file whose staged version differs from both the last commit and the disk (changed again or
      deleted there) loses that version by untracking: Ops asks first and names the files; Cancel
      changes nothing, not the ignore file either; if the staged version changes while the question
      is open, nothing happens and an error says so
  - a directory's base name is amber (`C.folder`) and keeps its trailing slash, so it reads as a
    folder
  - a section heading reads `Staged (3)` in `T.section`, at the bottom of its 28 px strip
- when an action takes the cursor row out of its place (add, untrack, ignore, delete), the cursor and
  the highlight go to the next row still there, else the nearest one above, and the preview shows
  it; with no other row left the cursor follows the file to its new section (TASK-246, as in Changes)
- a right click opens the row's menu, after targeting that row (or the highlight, when the row is in
  it), as in Purrage: `Open` (the file in the editor Settings names), `Ignore…` (the dialog), `Delete`
  (`x`; to the trash or for good, as Settings says); every row button and menu item has a tooltip and
  the pointer
- delete follows Settings: the trash by default, for good when that is chosen, and the question
  first only when Settings asks for one (`confirmDelete`, off by default) — the dialog's title and
  wording follow the choice (`Move to the trash?` / `Delete for good?`)
  - it deletes the rows the question named; if they changed or went away while it was open,
    nothing is deleted and an error says so
- all files (2026-11-23): a button in the list's header, left of the preview, ignore panes and
  reload buttons, and `T`, list every file git tracks too, so the mode doubles as a quick file
  browser beside the preview. This stretches the mode beyond git and ignore, on purpose
  - the clean tracked files come last, in a **Tracked** section; a changed file stays in its own
    section and is not listed twice; their letter is a muted `·`
  - a tracked row has untrack (`−`) and the eye (ignore and untrack), Open and Delete in the menu;
    no add
  - the paths come from `git ls-files`, read when it goes on and after each status refresh, and
    replaced only when they changed; off, nothing runs. The button is lit while it is on; the
    choice is remembered (`addIgnoreAllFiles`)
- the right-hand pane is Purrage's: one view at a time (`p` the ignore panes, `v` the preview), open
  at start on the view last used, remembered in `Prefs` (`sideView`)
  - a visible switch above it picks the ignore panes or the preview; the same key again hides the
    pane, the other key switches it; the close button on the switch hides it
  - Right / `l` (and Ctrl+Right) from the list goes to the pane shown, whatever its view, and
    Left / `h` comes back; Tab / Shift+Tab walk the switch's two buttons and then the pane, land on
    the switch from the list, and wrap round to the rail at both ends
  - Enter or Space on a switch button opens that view and moves the keys into the pane; the preview
    then scrolls with `j` / `k`, the arrows and the page keys, and Left / `h` / Esc goes back
  - its left edge drags (7 px, the resize cursor) between 280 px and 60 % of the window; 360 px
    until dragged, a double click on the edge goes back to it, and the width is remembered
    (`sidePaneWidth`)
  - under 600 px of window width it starts hidden; `p` or the switch still opens it for the session,
    and a later resize does not undo that choice
  - the preview reads the highlighted files once per change of the highlight, and only while it is
    the shown view (`renderPdf` from Settings decides whether PDF pages are drawn)
  - a markdown file (`.md`, `.markdown`) is drawn rendered: headings, lists, tables, code, quotes;
    the text stays selectable. The **Preview** button above the pane also flips rendered and raw:
    - with another view shown, a click shows the preview
    - with the preview showing a document (markdown, HTML, AsciiDoc), the button reads
      `Preview rendered` or `Preview raw`, and a click flips to the other (raw: the numbered lines)
    - without such a document it reads `Preview` and a click changes nothing
    - the choice is remembered (`previewRendered`). Both views are built at load, so the flip reads
      nothing
    - `v` and the header icon still show and hide the pane
  - links in rendered markdown work like a small browser: another markdown file shows in the
    preview (the mouse's back and forward buttons walk the trail); a picture from the repo is
    drawn
  - a picture is read as soon as a document is drawn, so every rendered view (markdown, HTML,
    AsciiDoc) asks first (`pictureRefusal`)
    - a file of this machine is drawn (HTML also bytes written into the page, `data:`)
    - a share on another machine (`\\server\share`, `file://server/share`, `//server/...`, a device
      path, or a link in the repo that leads to one) is never read; a document that is itself on a
      share may load from that share
    - nothing is fetched: a web address or any other scheme
    - in place of a refused picture: its alt text and why (a refused CSS background is just absent)
  - a link is repository content, so it is classified before anything acts on it
    (`classifyLink`)
    - only `http`, `https` and `mailto` go to the system (its browser or mail app)
    - a local path or `file:` URL stays in the preview: the file shows there with **Open** (or
      **Run** for a file Windows would execute), a second click whose tooltip names the absolute path
    - everything else (another scheme, control characters, a share on another machine) opens a
      **Link not opened** note with the reason, the link as text and **Copy**
    - a document that is itself on a share may link to files on that same share
  - rendering is a build option, on by default: `make configure markdown=off` builds without it
    (`packages/ops_markdown_off`), and the preview shows markdown as text without the switch
  - an HTML file (`.html`, `.htm`) gets the sentence with **Open** (the browser shows the real
    page) and, under it, the page drawn without a browser: tags and basic CSS, no JavaScript, no web
    requests. The same switch, the same links (an HTML page opens
    in the preview, an in-page anchor does nothing). `make configure html=off` builds without it
    (`packages/ops_html_off`, `flutter_widget_from_html_core` in `ops_html_on`)
  - an AsciiDoc file (`.adoc`, `.asciidoc`) is drawn the same way, over the same switch and links:
    the common subset is converted to HTML in Dart (`packages/ops_asciidoc_on`) and drawn by the
    HTML renderer, so sections, lists, tables, source/example/quote/sidebar blocks, the five
    admonitions, pictures and the inline marks look right. An `xref:` or `<<file.adoc,text>>` to
    another file opens in the preview, an anchor in the same file does nothing, `link:` and a bare
    web address go to the browser; `include::` is not followed (it reads another file) and says so.
    `make configure asciidoc=off` builds without it (`packages/ops_asciidoc_off`) and the preview
    shows AsciiDoc as text without the switch
  - neither view reads while the switch hides it: they mark themselves stale and load when shown
- both modes sit on one status store and one action queue (`Session.store`, `Session.actions`), so
  an action in one shows in the other; each keeps only its cursor, selection and filter
  - the store runs one `git status` at a time: a reload asked while one runs makes one more after
    it, so a burst of hints on a large folder (about 3 s per run in a home folder) is two runs, not
    one each (TASK-251)
- a cursor step stays one frame on a large list (TASK-251; about 1,500 rows in a home folder)
  - it redraws the two rows whose highlight changed and the count in the header; the header, the
    filter and the list are built again only when the rows change (`AddIgnoreState.selection`)
  - the preview follows the cursor without holding it up: the first step's file loads after its
    frame is drawn; while steps come quicker than 120 ms (a held key, the wheel), only the row the
    cursor rests on loads
- plain, Ctrl and Shift selection with the mouse; Shift+arrows, `e` (mark) and Ctrl+A with the keys
- Space adds the highlighted rows (untracks them when all are staged), Shift+Space ignores them at
  once, as Space stages or unstages in Changes
- the list steps with Shift + the wheel by Settings' wheel step (`wheelStep`, 5 rows by default),
  and with the wheel after a middle click by one row, like every other list; the wheel scrolls it
  otherwise
- the Ignore dialog (`i`, the row menu's `Ignore…`) is Purrage's dialog
  - it opens for every highlighted row, tracked ones too: ignoring a tracked file writes the rule
    and nothing else (untracking it is `u`)
  - Scope: chips _this file_, _this extension_, _this folder_ (`1 2 3` or `f x d`)
  - Where: the folder's `.gitignore` (for a folder row, one inside it, whose rule `*` ignores what is
    below it), the project `.gitignore`, or `.git/info/exclude`, each with its path and a check while
    chosen (`j` / `k`); a target whose file is not there yet says so and is created by the write; the
    default is the narrowest `.gitignore` that exists, else the project one
  - the targets come from the backend's pane load plus its untracked discovery, so an existing
    untracked nested `.gitignore` is not called missing
  - the preview: `3 files → 1 rule`, each rule once, and the rows the scope makes no rule for
  - Enter writes, Esc cancels; the Ignore button is off while nothing would be written
  - after a write the ignore panes select that file and centre the first new rule, without an
    animated scroll; a duplicate selects the file and does not scroll
- the Ignore panes (`p`) are Purrage's two panes, without the match lookup
  - left: every `.gitignore` of the project, the root one as `project .gitignore`, named by its
    folder otherwise; 35 % of the pane, at least 80 px
  - right: every line of the selected file as it is — rules, comments and blank lines, no numbers;
    one line each, cut with an ellipsis, at one fixed height from the text style
  - the list starts on the project file when it exists, else the first file, keeps the user's pick
    for the session, and never follows the cursor row; the files that govern the cursor row's folder
    are marked (a trial), without moving the selection
  - a line cursor: `j` / `k` move it, `Delete` deletes the line, `Enter` opens the file at it; the
    list and the lines are two Tab stops after the switch's buttons, `l` / `h` and Ctrl+arrow move
    between the panes
  - a line's right-click menu: Delete, Dirname, Flip, Open; the hover buttons stay (Dirname, Delete),
    the one exception to "no hover-only row buttons"
  - Dirname takes a positive rule one folder up (refusals: "dirname only works on positive rules",
    "please edit negation rules manually", "please edit wildcard rules manually", "no folder above
    this rule"), removes the line when the parent rule is already there; Flip toggles the leading
    `!` ("flip only works on rules")
  - an edit acts at once; the notice says what changed and has Undo, one at a time; a removed line
    comes back through `insertIgnoreLine`, and Undo refuses when the file changed meanwhile
  - the notice also counts the rows that left or came back ("2 files now ignored", "1 file back in
    the list"), from the status before and after, without an extra git call
  - Open in editor opens the file (or the line) through `EditorSession`; New here creates a
    `.gitignore` in the cursor row's folder through the backend (inside a directory row, at the root
    for a root file)
  - the files are read once on open (one `loadIgnorePanes`, then `untrackedIgnoreFiles`); again only
    when the status lists a changed `.gitignore` path or after the app's own write; picking another
    file reads that file, the `.gitignore` files above it and `.git/info/exclude` (the dead-rule
    check); a cursor move reads nothing
  - a line that can never have an effect is struck through and muted, and its tooltip says why: a
    negation under a folder an exclusion covers (git never looks inside it), a negation with nothing
    above it to re-include, or a line repeated with no rule between the two that could change what
    it does; decided from the rules alone, in `local/dead_rules.dart`, and a shape the check cannot
    decide is left alone rather than marked wrongly
  - a project without any `.gitignore` says "No .gitignore files" and offers Create project
    `.gitignore`
- ignore-file I/O goes through `RepoBackend` with repo-relative names (`IgnoreFileRef`), so a
  Neovim in a VM or over SSH works; no local absolute path, and no `ensureRepo()` on that path
- the global ignore file (`core.excludesFile`, `~/.config/git/ignore`) is not offered anywhere: git
  reads it, but this app does not write rules into a file outside the repository
<!-- }}} -->

#### History mode
<!-- {{{ history -->

A first cut (2026-11-28, OpenSpec change `ops-history-graph`, TASK-234), to look at and work from;
the Stack view of `history-mode` (TASK-190) is not built yet.

- the graph (left): the commits of the local branches and of `origin/main` / `origin/master`, newest
  first in topological order, the last 500
  - lanes on the left as in `git log --graph`, one colour per line of work, a ringed dot for a merge
  - the labels at a commit: local branches, remote ones (muted), tags (◆), in a column of their own
    between the lanes and the subject (2026-11-30): as wide on every row and empty at a commit
    without labels, so the subjects line up; each pill has a tooltip with its full name
  - subject, author, relative date (`45m`, `1d`, without "ago"; its tooltip has the date and time,
    `2026-11-28 22:33`), short hash
  - a merge commit's row has a slightly different background, a gradient that fades out to the
    right, as a marker between the commits around it (2026-11-30)
    - in the timeline and the grouped view, whichever columns are on; selection and hover replace it
    - a merge is a commit with more than one parent in git, whatever its subject says and whatever a
      filter rewrites (a path-limited log rewrites the parents, so both backends ask git for the
      merges); the ring on the dot and the detail's merge switch go by the same
    - with an older relay a path filter counts the rewritten parents
    - a merge whose subject is exactly `Merge branch 'x'` shows a tiny merge icon and `x` instead,
      2 px smaller than the other subjects; any other subject stays (also `… into main`), and the
      detail and the text filter keep the full one
    - the icon's room is in front of every subject and the heading, empty without the icon, so
      their text lines up
  - in a narrow pane a row gives way instead of overflowing
    - the lanes take at most 40 % of the row and draw closer together
    - the author goes first, then the hash, then the date, but never the last column showing
    - the labels' column takes at most 200 px and 40 % of what is left, whatever is in it; labels
      are cut short (a pill's tooltip has its name in full); the subject gets the rest
  - the columns menu (the button beside the range, 2026-11-30): lanes, labels, subject, author,
    date and hash, each with a check mark; a click shows or hides one and the menu stays open
    - at least one stays on: the last one showing is checked and dimmed
    - kept for all repositories as the names of the hidden ones (`historyHiddenColumns`): a column
      added later shows, an unknown name is dropped, a set that hides all of them is forgotten
    - the choice and what fits are separate: a checked column may not fit in a narrow pane, an
      unchecked one never comes back on its own, and a resize never changes the choice
    - the subject takes the room of a hidden column; without subject and labels the other columns
      follow the lanes
  - auto-fetch (2026-12-03, TASK-263, OpenSpec change `ops-remote-branches`; `HistoryAutoFetch`)
    - while History is shown and Settings > Git "Fetch remotes automatically in History" is on for
      the repository: a fetch of every remote on showing it when the last one is older than 5
      minutes, then every 5 minutes; one at a time; the timer stops when History is hidden, the
      repository changes or the setting goes off
    - the graph reloads only when a ref moved
    - a dim note in the header: `fetching…`, `fetched 14:02`, `fetched 14:02 · m1 unreachable`,
      `fetch failed`; the tooltip has the reason (a refused repo names the key); never a snackbar
    - a relay without the fetch call: auto-fetch off for the session, one note (`fetch needs a newer relay`)
    - the grouped view follows the choice, except for the lanes: it always has its dot; with only
      the lanes and / or the labels on, the subject is shown there too and the choice stays
  - a heading row above the list names the columns (2026-11-30), in the timeline and the grouped view
    - it lines up with the columns at any width (laid out as the rows are) and stays put when the
      list scrolls; a column that is hidden or doesn't fit has no heading, nor has the grouped
      view's dot
    - a right click on it opens the columns menu at the pointer, the same one as the button's; a
      click on it closes the menu, and the list has the keys again
- the line of work a commit came on: the default branch claims its first-parent line first, then
  each other local branch (an ancestor's before its descendants'); a merged and deleted branch takes
  the name its merge commit gives it (`Merge branch 'x'`, `Merge pull request #n from o/x`), else
  "unnamed"
- stacks: a branch whose nearest local ancestor branch is not the default branch has a coloured bar
  on its rows; "on <parent> · N commits" is only in the tooltip of its pill (2026-11-30), as it is
  for the pills of the grouped view's branch headings
- the detail (right, top): subject, the line of work (branch, deleted, on <parent>, merged into
  <x> by <sha>), author with email and date, the committer when different, the hash (copy), the
  parents (a click jumps to one), the message, the files with +/− counts
- the diff (right, bottom): the selected file against the first parent (a merge: what it brought
  in; a root commit: against nothing), Unified / Split from the view bar
- a merge commit's detail has a switch (`m`): what the merge itself did, its combined diff
  (`git show --cc`, as a diff against the first parent: only the hunks where the result differs
  from every parent), and back; a clean merge has none ("A clean merge")
- the divider between the graph and the detail (2026-11-30)
  - drags, at least 280 px a side; until then 5 : 6; a double click goes back to that
  - the width is kept for all repositories (`historyDetailWidth`), saved at the end of a drag
  - a drag rebuilds neither side (`history.resizeDetail` times it, once per frame;
    `test/history_resize_timing_test.dart` prints it for a long graph and a large diff)
- a button in the graph's header hides or shows the detail (kept, `historyDetail`); without it the
  graph has all the room; Right in the graph shows it again and goes into it
- a narrow mode
  - no room for 280 px a side: both at 5 : 6, the divider doesn't drag; the dragged width comes
    back when there is room
  - the smaller side of 5 : 6 under 200 px (`historySplitMin`): one side at a time
    - the header's button, or Right, goes to the detail; its **Graph** button, or Left, goes back
    - this doesn't change the kept choice: with room again the detail is shown or hidden as before
    - `/` and `p` bring the graph back, their fields are there
  - the header cuts its title short first, then the range label
- loads when the mode first gets the keys, again on a git change; a commit's detail is fetched once
- the range (round 2, 2026-11-28): a split button in the header, "7 days ▾"
  - the label (or `t`) steps 7 days → 30 days → 6 months → 1 year → 3 years → full history →
    7 days; ▾ lists all six
  - kept per repo in the state file (`historyRange:<root>`)
  - a first visit starts at 7 days (30 until 2026-11-30; a saved range stays) and widens on its own until the range has a commit (and keeps
    that); a saved range with nothing in it widens too, without saving; only a repo without any
    commit says "No commits yet"
  - pages of 500 (`--skip`), the next one when the list reaches its end; the title says `500+`
    while more is left
  - a local branch whose tip is in the range pulls in its older commits back to where it leaves
    the default branch (`git log ^main <branches>`, at most 2000), merged into the list in
    topological order (newest committer date first)
- the grouped view (`c`, the tree button in the header): one foldable heading per stack ("stack:
  PR-a → PR-b, 3 commits"; a stack is a branch off the default branch with the ones stacked on it),
  under it a heading per branch and its commits; the commits in no stack under a last heading,
  folded at first; `j` / `k` walk the unfolded commits in that order
- filters, to try out (Esc clears all three)
  - only this stack (`f` on a commit; `f` again, or the chip's ×, for everything): its commits
    and the commit it starts from
  - text over subjects, authors and hashes (the loaded commits; the full message body is not
    searched)
  - a path (typed, on Enter; or a file's right-click menu in the detail: the file or its folder):
    git's own path-limited log with rewritten parents, in the current range, one page
  - a filtered list is laid out anew: a hidden parent's line goes on to its nearest shown ancestor
<!-- }}} -->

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

#### Repos mode (was Directories)

<!-- {{{ -->
- official name: Repos mode; "crawler mode" and the older "Directories" are synonyms for the same
  mode (the rail label and the title stay "Repos")
- works in a local session and while connected to Neovim; with no session the start screen takes
  its place
- Esc toggles between the list and the start screen (recent entries, open folder, connect); so does
  the Start / Repos chip on the filter row
  - the existing Esc steps come first: leave the filter, clear its text, then the start screen
  - showing the screen keeps the session open; Esc on it, also from a text field, returns to the
    list with the same cursor and scroll
  - opening a recent entry or a folder, connecting or starting a Neovim replaces the session and
    lands on the new repo list
  - a failed attempt stays on the screen with the error: the old session is already dropped
  - leaving the mode and coming back shows the list
- the title, crawl line and filter row stay above both screens; below them is either the repo list
  or the start / connect / recent content
- header: the mode title ("Repos"), and on the right only while the session is a Neovim backend
  (`BackendKind.nvim`) the "New Neovim per directory" switch; a local folder session hides it
  (local still has an ExternalEditor for Open, so the gate is the backend kind, not `hasEditor`)
- below the title: the crawl line (start folder, status, then "scan from:" and the drive buttons)
- filter row: labeled Up, Refresh and Start/Repos controls sit left of the filter field; the whole
  chip is the tap target; tooltips keep the longer explanations
  - Up: crawl from the parent folder
  - Refresh: look again (`r`)
  - Start (on the list) / Repos (on the start screen): toggle the start screen; same as Esc after
    the filter steps
  - while the start screen shows, the filter narrows its Recent entries (by folder or address) and
    picks no repo; `/` on the screen focuses it, `Esc` / `Down` / `Tab` go back to Recent on the
    first match, `Enter` opens it (TASK-241, 2026-12-04; it used to be out of the focus order)
  - the start screen's Recent cursor is kept while the list shows: `Esc` away and back finds it
    where it was
  - the field fills the rest of the row
- rows follow Purrage's Directories list: the folder icon, the folder right-aligned in monospace
  `muted` with its trailing slash, then the base name
  - a name is amber (`C.folder`); a stale hint's is faint
  - the Active Directory keeps the amber name and is marked by a 3 px accent bar, the accent tint
    (`C.current`) and its "Active Directory" label in the accent
  - the label sits in a fixed slot as wide as the longest one ("no longer a repository"), so the
    folder's right edge and the name's left edge line up on every row
  - a row has no buttons: everything is in its right-click menu
- a right click opens the row's menu, as in Purrage: `Manage` (make it the Active Directory and open
  the project), `Open` (the folder in the editor or the file manager, as Settings says), `Terminal`,
  and `Crawl from here`; a stale hint offers only `Remove`
- lists the start dirs of the genja-startdirs plugin,
  in the same order as its Telescope picker (`:Telescope mydirs`, by frecency)
  - without genja-startdirs: the dirs of Neovim's recent files (`v:oldfiles`), most recent first
  - the backend provides the list, the app reads no files itself
- picking a dir counts as a use for genja-startdirs (the backend calls its `touch`, like its picker)
  - without genja-startdirs there is nothing to count
- the list is filterable;
  when the filter leaves one item, it is selected and becomes the Active Directory.
  - switching to this mode (keys or the rail) the first time puts the keyboard in the filter; later,
    where it was when the mode was left;
    Esc, Tab or arrow down move it to the list
- clicking an item selects it as the Active Directory;
  clicking the Active Directory once more opens the project, in the first mode with something to do
  - Pull request when there is a local branch besides the default one (`main`, else `master`):
    something to review
  - else Changes when the checkout has uncommitted changes
  - else Tasks, even when there are no tasks
  - when git can't tell (not a repo), Tasks
- the Active Directory
  - in a local session: the other modes work on that folder
  - with Neovim: default is `:cd` there; the backend follows the cwd, sends a new git snapshot and
    every mode reloads
  - a toggle in this view, "New Neovim per directory" (Neovim only, hidden in local): picking a
    dir starts a new Neovim instance there and the app connects to it
<!-- }}} -->


## non-functional remarks

A Note on cloning or imitating Github Desktop, Linear and Meld. The author is grateful to all three for creating those
products and their vision, of how things work, with utmost humility and gratitude. Meld (open source, GPL) is the model for picking either side of a conflict hunk.

## Performance

- a click shows its result in the next frame; the backend answer follows
  - Tasks checkboxes, status and priority: the edit applies in memory, only the edited file is parsed again
  - the reload that our own write sets off is skipped; a reload that started before an edit keeps the edit
  - Changes stage and unstage of whole files: the file moves to the other list at once;
    the status after git answers keeps it there or puts it back, and the error shows
  - hunk staging waits for git: the other hunks' line numbers shift
- hidden modes stay idle on git hints (TASK-192)
  - the shell tells the session which mode is shown (`Session.shownMode`); Pull request, Changes, History,
    Add and Ignore (also its ignore panes) and Tasks (with Pull request) skip a hint while hidden, mark
    themselves stale, and refresh once when shown; a mode that is not stale makes no call when shown
  - stays live while hidden: the status store (Changes and Add and Ignore read it), the Tasks planning
    watcher, the connection, jobs and everything the status bar shows
- an interaction costs what it changes on screen, not what the app holds (2026-11-19)
  - a cursor move (arrows, J/K, a click on a row) moves the highlight: the rows of Add and Ignore,
    Changes and Tasks are built once per change of what they show, not per key
  - a mode switch rebuilds only the mode stack: the mode views stay the same instances until
    their inputs change, so the hidden modes do no work
  - the rail snaps its width; only its labels fade in
  - dragging the edge of the Add and Ignore side pane lays the list and the pane out at the new
    width but rebuilds neither of them
  - a window resize lays out only the shown mode: the hidden ones keep the size they had and are
    laid out at the new one when shown; a hidden mode that changes (a load) is laid out at its old
    size, so it never stays half done
  - a window resize over Help freezes the table, scales it uniformly to the new width, and reflows
    150 ms after the last change; descriptions are one line while resizing, and a column never goes
    below 250 px (the right edge clips instead)
  - debug builds show a badge in the middle of the pane being dragged, `width X height` in px
    (orange on deep blue); release builds keep no badge (`lib/ui/resize_badge.dart`)
  - no resizable pane goes below 280 px (Add and Ignore's side pane, Pull request and Changes)
- Settings are read where they are used, not copied at startup: a choice applies at once to the next
  delete, the next wheel notch and the pane, and a restart starts on the saved choices
- UI timing instrumentation, on in debug and profile builds, off in release; `NVIMOS_TIMING=1` / `0` overrides
  - hooked where actions already pass, not in click handlers:
    every backend call (`rpc <module>.<fn>`), the state actions (`tasks.edit`, `changes.stage`, ...)
    with their phases (`/optimistic`, `/paint`, `/git`, `/saved`), and every pointer down to the next frame
  - mode switches: `shell.setMode` (to the new mode on screen) and `shell.railClick` (`/tap`:
    mouse down to the handler, so a gesture that waits shows; `/paint`)
  - `addIgnore.move`: an arrow key to the frame with the new cursor
  - `addIgnore.resizeSide`: a drag step on the side pane's edge to the frame at the new width
  - `help.resize`: a window width change in Help to the frame at the new column layout
  - per action: count, p50, p95, max in ms
  - written to `%APPDATA%/nvimos/ui-timing.json` every minute and on quit: the last 30 sessions and totals
- Performance run history stays in **local state**, not in the git repo (2026-12-03)
  - `out/` is regenerable junk (builds, unpacked fixtures, logs): wipe anytime
  - snappy-app run JSONs and `history.tsv` live under `%APPDATA%/nvimos/snappy-app/` (same tree as
    ui-timing and prefs), not under the checkout
  - ui-timing stays there too; do not commit session dumps or history TSVs into ops
  - the checked-in `test/fixtures/snappy_app_baseline.json` is only the drift **bar** (taken on purpose
    with `make snappy-baseline`, committed by hand) — not the trail of every run
  - later: a separate results store (e.g. AWS) may hold long history across machines; until then,
    local AppData only, and copy that folder if a machine move must keep the trail

## App icon

_not strictly normative_

- goal: `ops.exe` should not look like any other Flutter app, nor like Neovim itself
  - drawn from what the Flutter and Neovim logos share, copying neither:
    flat slabs, pointed ends cut at 45°, green and blue
- how we got there (OpenSpec change `ops-app-icon` in `nvimos-meta`, concept pages next to its proposal)
  - four first concepts: a prompt (chevron and block cursor), two pillars joined by a diagonal,
    a diamond, a split tile; the prompt was the favourite
  - rejected: the prompt looks like a terminal, and says nothing about Ops or about a front end
  - variants of the prompt with a window frame, a task list, an "o", a cursor that is a window: not
    wanted; the chevron was the wrong thing to keep
  - kept from the logos: the pointed 45° ends, the green and the blue
  - the word "ops" drawn as letters in that style, as three tiles: `ops`, `op`, `o`
    - `ops`: strokes turn to blocks at 16 px; `op`: readable, but half a word; `o`: sturdiest
  - chosen: the single `o`
  - then: no tile, like the Neovim logo, so it blends into any taskbar; the ring grows to fill the icon
    and keeps its tall proportions
- the icon
  - one tall octagonal ring on a transparent background, the corners of the octagon are the 45° cuts
  - green on the upper left, blue on the lower right, split on the 45° line
  - a small sky-blue triangle folded into the top right corner, the nod to the Flutter bars
- files
  - source: `assets/icon/ops.svg`, only `<polygon>`
  - `make icon` (`tool/icon.ps1`) renders 16, 24, 32, 48 and 256 px into `windows/runner/resources/app_icon.ico`
  - a debug build gets its own look: `assets/icon/ops-dev.svg`, the same ring with a wrench laid
    over it (handle from the bottom-right corner, head at the middle, jaw open to the upper left),
    rendered into `app_icon_dev.ico`; `Runner.rc` picks it under `_DEBUG`, so `make dev`, `run` and
    `live` show the wrench, while `build`, `single` and `release` keep the plain ring

## Testing without hands

_not strictly normative_

- the manual pass (Phase 1 of `working WIP continue.md`) has a machine half: `make test-widgets`
  (`tool/visual_pass_test.dart`) opens the real window over a throwaway repository through the local
  backend, presses the real keys, clicks with the real mouse, checks what the screen says and saves
  a PNG of every step in `out/visual`, with `shots.md` naming the Phase 1 item each one stands for
  - a widget test, not a golden test: the checks are ordinary expectations, so a font or a colour
    cannot turn it red; the ONGs are evidence, not a pixel contract
  - about 45 seconds, nothing built, no window on the desktop, no user, no Neovim (a file written
    outside the app is the same watcher event a Neovim write is)
  - what a screen cannot show stays with the user: the window's own chrome and the exe's icon (the
    `GCL_HICON` reading settles those), the feel of a mode, the log of a `make live` run
  - the shots are drawn with the machine's fonts, but text whose style carries no family of its own
    (tooltip bubbles, some `TextButton` labels) comes out as `flutter test`'s square glyphs
- its print-true twin is `make shots-live` (`tool/shots_live.ps1`): starts the built exe (so `make
  dev` first), captures the real window with `PrintWindow` - frame, title bar, icon, real fonts -
  and optionally walks a few modes with `modes=1,5` (Alt+<n> then Enter). No assertions, and it
  takes the keyboard for that walk, so it answers "how does it look", not "is it right"
- real Win32 focus (live `gi`, Escape then Alt+[/]): `make test-interactive` (`tool/interactive/`),
  not part of `make test`; needs `make dev` and AutoHotkey v2
  - one running app for all cases; before each it is put back to a known state without a restart
    (dialogs closed, nothing to go back to, Pull request, the shell has the keys)
- responsiveness is checked on real loads, not on toy repositories (`make snappy`, `make
  snappy-app`; build details in CLAUDE.md)
  - the Tasks mode on a snapshot of the planning repository
  - Changes, Add and Ignore and Pull request on a fixture of a busy home folder: about 1,500 rows,
    nested repositories, and a branch of 30 commits for Pull request (TASK-252)
  - the gate is what an interaction rebuilds (a cursor step redraws the rows it changes, not the
    list); the profile app holds each interaction to one frame (16.7 ms) against a baseline
  - each `make snappy-app` run appends key p90s to `%APPDATA%/nvimos/snappy-app/history.tsv` (local
    trail; not git); full run JSON beside it; baseline in the repo is the bar only
  - what is known to be over: Changes and Pull request still rebuild their file tree per step, and
    a stage in Changes and a move in Pull request take several frames in a profile build (the
    follow-up of TASK-251)
  - later: a long history for History, and repositories the size of Unreal Engine and PHP (OpenSpec
    change `ops-support-big-repos`, Q1 2027)
- a Mac runs the checks beside the Windows machine (OpenSpec change `ops-mac-runner`, TASK-255,
  2026-12-03): `make mac-snappy` pushes the branch to it and runs the snappy checks there while work
  goes on here; `dirty=1` takes the uncommitted changes too
  - the Mac can be reset at any time, so `make mac-bootstrap` sets it up from nothing and does
    nothing when it is already set up; build details in CLAUDE.md
  - the aim is an app that stays snappy on hardware slower than the Mac (an M1 Pro, much faster
    than the Windows machine): the Mac gets stricter time budgets of its own (TASK-256, to do)
  - later: the whole suite, a macOS build, and the profile app (`snappy-app`) on the Mac
  - the local models on the Mac (`make mac-ollama`) are machine setup, not part of Ops; they live
    in this repository only until they find a home of their own
