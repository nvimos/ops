<!-- vim: set nowrap fdm=marker: -->

# Plan: Keys

Part of [PLAN.md](../PLAN.md). This file owns the Keys tables of every mode, the mouse buttons, back and forward.

### Keys

From vim, fugitive and vifm conventions; all built. The Help mode (`?`) lists them in the app.
Keys act on the focused pane; while a text field has focus, keys type into it,
except Esc (leave the field), Enter (confirm) and `?` in an empty search or filter field (Help).
`/` and `?` share a key on many layouts, so both go by the character typed, not by the key.
A plain-letter command does not run while Alt or Meta is held without Ctrl; Ctrl+Alt (AltGr) still
types its character, brackets and braces included; the shell's Ctrl+D and Ctrl+U do not fire under
AltGr. The commands that read a character go through one entry point
(`KeySequence.press`, `commandChar`), so a view cannot bypass the rule (TASK-300).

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
| `zb`               | merge view: show / hide the base column; `]c` / `[c` move between conflicts |
| `Alt+Left` / `Alt+Right` | merge view: take ours / theirs into the result    |
| `Alt+Down` / `Alt+Up` | merge view: take both, ours first / theirs first     |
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
| `v`                | the next view: graph, unmerged, lanes, worktrees, and round |
| `u`                | the map of the current branch and the local branches not merged into it; again or `Esc`: the history |
| `L`                | the lanes: a column per branch not merged into the default branch, stacks downwards, no crossing lines; again or `Esc`: the history; `u` goes to the map |
| `T`                | the worktrees: a table of branch pills and folders; again or `Esc`: the history |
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
