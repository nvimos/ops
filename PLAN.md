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

## Where the rest is

The plan is this file and `plan-md/`. A behavior is written in one place: its area file, or here when it
holds across areas. A section named in the text ("Repos mode", "Keys") is in the file that owns it.

| File | Owns |
|------|------|
| [keys.md](plan-md/keys.md) | the Keys tables of every mode, the mouse buttons, back and forward |
| [architecture.md](plan-md/architecture.md) | where the code lives under `lib/` and `test/`, what each file does |
| [window.md](plan-md/window.md) | the window layout, search fields, lists, the start (Connect to Neovim) screen, the mode rail, the debug bar, the status bar |
| [style.md](plan-md/style.md) | colours, type, spacing and rows as they are, and the open decisions on them |
| [pull-request.md](plan-md/pull-request.md) | the review of two branches: pickers, commits, file tree, diff views, merging |
| [changes.md](plan-md/changes.md) | the working tree: staging, discard, branch switcher, conflicts, commit |
| [tasks.md](plan-md/tasks.md) | Backlog.md and OpenSpec: parsing, edits, lists, sorting, milestones, deadlines |
| [add-and-ignore.md](plan-md/add-and-ignore.md) | the file list, its actions, the preview, the Ignore dialog and panes |
| [history.md](plan-md/history.md) | the commit graph, commit detail and diff, range and filters |
| [settings.md](plan-md/settings.md) | every setting, its default and where it is saved |
| [repos.md](plan-md/repos.md) | the repository list and crawl, the Active Directory |
| [testing.md](plan-md/testing.md) | the visual pass, interactive, snappy and Mac checks |
| [app-icon.md](plan-md/app-icon.md) | the icon, how it came about and its files |
| [decisions.md](plan-md/decisions.md) | early decisions and what porting Purrage settled (not strictly normative) |
| this file | the intro, conventions, general requirements, how errors show, performance |

## General requirements

- The app is continuously in sync with a running Neovim instance that serves as the backend.
- Any errors from the backend should replace their view or ui-element and be selectable text (the trace).
  - errors from actions (stage, commit, archive, ...) show as a short snackbar
    with a Details link that opens the selectable trace
  - an error can carry an action button beside its message: git refusing a checkout because another
    worktree holds the branch (`'main' is already used by worktree at '<folder>'`) shows
    "Switch to that worktree", which opens that folder (local backend; with Neovim no button)

- A branch is never brought up to date by merging base into it (the user, 2026-12-10)
  - such a merge pulls into the branch everything base gained meanwhile, work the branch is not
    about, and its history then mixes the two
  - when base moved: refuse what would need it, say why (name the new commits on base) and offer a
    rebase onto the new base
  - this holds for a PR branch and for a merge branch (`merge/<head>`) alike; the one merge of a
    branch is into its base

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
    - resolving a link is asked of the file system, which may not answer: an OSFMount RAM disk
      fails every `resolveSymbolicLinks` with "Incorrect function", so use `resolvedPath` /
      `resolvedPathSync` (`lib/local/paths.dart`), which fall back to the path as written then
    - a path that does not exist is still an error, never a fallback: it started a real process
      where an immediate error belonged, and a widget test waited on it forever (fake async)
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
  - a click whose action takes a moment shows on its own control that it runs, until it is done
    (the status bar's hot reload and restart pulse, see "Status bar"); a failure stops it and shows
    the error
  - the file rows of the file lists keep their +/− counts at the right edge, lined up in columns,
    and a mark on a file shows beside its name, not in a group of its own (see style.md, list rows)
  - no double clicks: a click acts on the release, never held back to see whether a second follows
    (Purrage's double click to open went; Open is in the row menu)
    - the one exception: a double click on a resizable pane's edge resets its width (a click there
      does nothing, so nothing waits)

- Keyboard inputs for navigation, switching modes, toggling or selecting items
  - use imagination if needed or follow vim/neovim conventions
  - or/and interpret how vimium does things
  - or/and interpret how vifm does things
  - imagining/interpreting keys applies if the spec does not says which keys to use and how and what for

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
