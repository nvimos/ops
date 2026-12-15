<!-- vim: set nowrap fdm=marker: -->

# Plan: Changes mode

Part of [PLAN.md](../PLAN.md). This file owns the working tree: staging, discard, branch switcher, conflicts, commit.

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
  - Pull request with base and head on the same branch behind its upstream: one bar, not one per
    side (TASK-296, offers deduped by branch name)
  - the checked-out branch with uncommitted changes: the modal of a switch ("Stash and
    fast-forward", "Fast-forward and discard"), listing the untracked files the upstream has too
    - after "Stash and fast-forward" the changes come back when they merge cleanly with what
      arrived, also in a file both changed; on a clash the branch still moves, the changes stay in
      the stash, no conflict markers are written, and a plain note names the files and the stash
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
