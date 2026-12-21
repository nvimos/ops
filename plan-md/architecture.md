<!-- vim: set nowrap fdm=marker: -->

# Plan: Architecture

Part of [PLAN.md](../PLAN.md). This file owns where the code lives under `lib/` and `test/`, what each file does.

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
    living specs, milestones
  - `workspace.dart`: loads the planning files through the backend, links them, keeps them in
    memory and reads again only the files the planning watcher names, filters them by project
  - `projects.dart`: which of a task's tags name a project, the other names of a project, and
    the warning for an unknown one
  - `commit_marks.dart`: the tasks and proposals commit messages name, and the branches that do
  - `sorter.dart`: the sorting modes and direction of a list (the buttons are `SortButtons` in `ui/tasks/tasks_nav.dart`)
  - `edits.dart`: line-level edits that refuse to apply if the file changed meanwhile; the checkbox
    mark cycle (open, x, ., ~, n) of the Neovim tilde plugin
  - `archive.dart`, `inbox.dart`: archiving a change into its spec, the inbox
  - `browser.dart`: what the list shows: the view, the filter, the grouping and the sort
  - `milestones.dart`: which milestone holds a change
  - `deadlines.dart`, `day_clock.dart`: what is due and in which group, and the day moving on
  - `auto_status.dart`: the status a task moves to when its last box is ticked

- `query_filter.dart`: the filter query every text filter shares (`compileQueryMatcher`): words and
  phrases, braces, regex, globs, boolean composition and literal paths (see
  [window.md](window.md))

- `timing/ui_timing.dart`: UI timing instrumentation (see Performance)

- `ui/`
  - `shell.dart`: the window, mode rail, status bar
  - `connect.dart`, `pr_view.dart`, `changes_view.dart`, `tasks/`: the views below (aka Modes)
  - `diff_view.dart`, `file_tree.dart`, `widgets.dart`, `theme.dart`: shared pieces; `HoverRow`
    declares its pointer handlers and assembles its content and decoration from named pieces
  - `nav_history.dart`: the back stack (`NavHistory`, `NavScope`) behind the mouse's back button;
    its forward stack exists, but no jump records how to repeat itself yet (TASK-422)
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
  - `ui_dump.dart`: the screen as text for the Copy state button; `UiRegion` names a pane
  - `network_dialog.dart`: the modal with the slowest requests, opened from the debug bar
  - `mode_rail.dart`, `help_view.dart`, `status_bar.dart`: the rail, the Help mode, the status bar

- `test/`: unit tests per state and parser; `test/support/nvim.dart` runs a headless Neovim
  with the backend for the RPC and backend tests; the ignore backend contract runs against
  `LocalBackend` and a fake remote backend, and the relay's `nvimos.gitignore` has its own Lua tests
