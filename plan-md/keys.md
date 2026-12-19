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

Everywhere

| Key | Action |
| --- | --- |
| `Alt+[]` | previous or next mode (also the mouse wheel on the rail); the keys go back where they were in it |
| `Alt+1…9` | mode by its place on the rail |
| `<  >` | on the rail: collapse or expand it |
| `Ctrl+B` | expand or collapse the sidebar |
| `Ctrl+Shift+C` | the commit message as a dialog: Accept commits what is staged, Hide keeps the text, Cancel clears it |
| `Shift+P` | the Pull request mode, head picker focused with its list of branches open |
| `?` | this list (the Help mode), also from an empty search field; again: back to where you were |
| `b` | show or hide the debug bar |
| `Tab` | next element |
| `Shift+Tab` | previous element |
| `Ctrl+{up}{down}{left}{right}` | jump to the pane in that direction |

Any list

| Key | Action |
| --- | --- |
| `jk, sw, {up}{down}` | navigate |
| `Shift+{up}{down}, JK` | scroll fast |
| `gg  G` | first or last item |
| `{ }` | three items up or down in a list |
| `Ctrl+DU` | half a page down or up |
| `Page{up}{down}` | a page less one item up or down: the last row seen stays on screen (lists, diffs, the preview, Help, Settings) |
| `Enter` | open or pick the item |
| `o` | open it in Neovim; in a local folder, in the editor Settings names |
| `hl, ad, {left}{right}` | navigate |
| `WASD` | as the arrows (Tasks and Directories: only w and s, no panes) |

Pull request

| Key | Action |
| --- | --- |
| `i  gi` | go to the base input |
| `2gi` | go to the head input |
| `{left}{right}` | in an input's list, on a remote's header: close or open the remote |
| `F5` | in an input's list: fetch the remote under the cursor (all on a local branch) |
| `gs` | swap base and head |
| `[f  ]f` | previous or next file |
| `[c  ]c` | previous or next hunk |
| `zc  zo` | fold or unfold the file's folder |
| `zR  zM` | expand or collapse all folders (PR, Changes) |
| `v` | unified or side-by-side (PR, Changes) |
| `Z` | next view: unified, side-by-side, merge (PR, Changes; the view bar has a button for each) |
| `zb` | merge view: show or hide the base (common ancestor) column; ]c [c move between conflicts |
| `Alt+{left}  Alt+{right}` | merge view: take ours or theirs into the result |
| `Alt+{down}  Alt+{up}` | merge view: take both, ours first or theirs first |
| `Alt+C` | merge view: combine line by line, each side's change |
| `zw` | toggle text wrapping |
| `zh` | toggle hunk headers |
| `Enter` | on a commit: show only that commit |
| `Esc` | back from one commit to all commits |

Changes

| Key | Action |
| --- | --- |
| `C` | go to the branch switcher and open its list (any mode) |
| `gi` | go to the branch input, without opening its list |
| `{left}{right}` | in the branch list, on a remote's header: close or open the remote |
| `F5` | in the branch list: fetch the remote under the cursor (all on a local branch) |
| `Enter` | on a remote branch in the branch list: detach, track it or ask, as Settings says (Git tab); while detached Tasks' branch marks and stack features stay quiet |
| `[c  ]c` | previous or next hunk |
| `Space` | stage in CHANGES, unstage in STAGED: the hunk, or the file |
| `t  u` | stage (track) or unstage the hunk, or the file |
| `X` | discard (asks first) |
| `cc` | write the commit message |
| `Ctrl+Enter` | commit (in the message) |
| `Esc` | back from the message to the files |

Tasks

| Key | Action |
| --- | --- |
| `/` | filter |
| `Esc` | close the detail panel |
| `.` | widen or narrow the detail panel |
| `c  t  p` | new task, cycle status, cycle priority |
| `r` | read every planning file again (also the button by the project name) |
| `Ctrl+K` | command palette |
| `Shift+A` | filter only this or all projects |

Repos

| Key | Action |
| --- | --- |
| `Enter` | make it the Active Directory |
| `/` | filter |
| `n` | New Neovim per directory (Neovim only) |
| `Esc` | clear the filter; then the start screen, and back (the Start or Repos chip too) |

Start screen

| Key | Action |
| --- | --- |
| `jk, sw, {up}{down}` | next or previous recent entry; past the last: the folder field |
| `Enter` | open the recent entry |
| `Delete` | forget the recent entry |
| `Tab  Shift+Tab` | every field and button, then the mode rail |
| `/` | in Repos: the filter, which narrows the recent entries |
| `Esc` | in Repos: back to the list |

History

| Key | Action |
| --- | --- |
| `jk, sw, {up}{down}` | next or previous commit (file, in the files; scroll, in the diff) |
| `hl, ad, {left}{right}` | graph, files, diff (right shows a hidden detail) |
| `Enter` | in the files: show the diff |
| `gg  G` | first, last commit |
| `t` | the next wider time range |
| `c` | timeline or grouped by stack |
| `f` | only this stack; again: everything |
| `b` | choose the branches to draw (local and remote) |
| `v  u  L  T` | v steps through the views; the map of unmerged branches; the lanes, a column per branch; the worktrees; again or Esc: the history |
| `/  p` | search messages, authors, hashes; filter by path |
| `Esc` | clear the filters |
| `m` | a merge: what it did itself, or all it brought in |
| `y  r` | copy the hash; reload |

Add and Ignore

| Key | Action |
| --- | --- |
| `Space` | add the highlighted; staged ones are untracked |
| `t  u` | add or untrack the highlighted |
| `i  I, Shift+Space` | ignore: dialog, or at once (a tracked row is untracked too) |
| `x  p  v  r` | delete; the side pane: ignore panes or preview; reload |
| `T` | all files: every tracked file too, to browse and preview |
| `e  Ctrl+A` | mark (highlight) the row, every row |

Ignore panes

| Key | Action |
| --- | --- |
| `Tab` | the pane switch, then the .gitignore list and the lines |
| `jk, sw, {up}{down}` | pick a file, or move the line cursor |
| `hl, ad, {left}{right}` | between the file list and the lines |
| `Ctrl+{left}{right}` | jump between the panes |
| `Enter` | open the file, or the line, in the editor |
| `Delete` | delete the line (the notice has Undo) |
| `Shift+wheel` | scroll the lines |
| `Right click` | a line: Delete, Dirname, Flip, Open |

Ignore dialog

| Key | Action |
| --- | --- |
| `1 2 3  f x d` | scope: this file, this extension, this folder |
| `j  k` | where the rule goes |
| `Enter  Esc` | write the rule, close without writing |

Settings

| Key | Action |
| --- | --- |
| `hl, ad, {left}{right}` | on the tab row: the previous or next tab |
| `jk, ws, {up}{down}` | scroll the page 3 lines, with Shift 10; the page keys a view less one line |
| `/` | search every setting; only the matches show, from all tabs |
| `Esc` | in the search field: clear it, the tab comes back; Down goes into the results |

Mouse

| Key | Action |
| --- | --- |
| `Shift+wheel` | Facets, task list, file lists, Repos: the wheel step in items |
| `Middle click` | Facets, task list, file lists, Repos: wheel steps items or scrolls |
| `Click` | pick or select; checkbox ticks; Active Directory again: Tasks |
| `Right click,Ctrl+click` | checkbox: next mark |
| `Ctrl+click` | task: open its file in nvim-qt |
| `Back` | the previous place: a task link, a mode switch, a markdown link |
| `Forward` | redo the jump Back undid (a markdown link) |
| `Click a markdown or HTML link` | preview: a file shows there; web and mail links open; others show as text |
| `Drag a rail icon` | reorder the modes; the order is remembered |
| `Right click a rail icon` | hide that mode; Settings shows it again |

Security

| Key | Action |
| --- | --- |
| `Remote` | SSH port forwarding to a loopback Neovim; see SECURITY.md |
| `Badge` | a non-loopback address shows remote, unencrypted and is not saved in Recent |
| `Token` | a token on nvimos.attach does not protect nvim_exec_lua; only bind and transport do |
| `Serve` | :NvimosServe refuses a non-loopback bind unless called with ! |

<!-- }}} -->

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
