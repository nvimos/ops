<!-- vim: set nowrap fdm=marker: -->

# Plan: Pull request mode

Part of [PLAN.md](../PLAN.md). This file owns the review of two branches: pickers, commits, file tree, diff views, merging.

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
                keeps the stash; a base that moved meanwhile puts the stash back; when the stash
                cannot be applied the note gives `git stash apply <sha>` to run by hand
              - Discard my edits (red): those files go back to the old base's text (a file it lacks
                is removed), then the folder moves
              - Move base only: base moves, the folder stays where it was; the note says so
              - Refuse (also Esc): nothing happens
          - a pre-flight `git merge-tree --write-tree` runs first, read only: with no conflict the merge
            runs as above; with one, nothing is merged and the merge waits in its worktree (below)
          - the same check runs on every load of the pair: the files that would conflict stay in the
            file tree with the rest (selectable, their diff shown), each with a red warning triangle
            beside its name, and the folder icon of a folder that holds one is red; a check that fails (a git error) shows "Conflict check failed" with its
            short text and Details above the tree, and the lists stay as they are
          - done: a short note "Merged head into base" (or "no conflicts after all"); with a kept stash
            or a folder left behind, the note says that too; the lists refresh
        - the merge worktree, for a merge with conflicts
          - `%TEMP%\nvimos-ops\<repo>\merge-<branch>`, or beside the main checkout by the setting
            below (`<branch>` is head, `/` becomes `-`; the system's temp folder when `TEMP` is
            unset), one per head branch; older versions used `%TEMP%\nvimos-ops\merge.<repo>.<branch>`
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
            the merge worktree, not in diff mode) and "add"; the open file in the merge view at the
            right
          - the merge view (OpenSpec change `ops-merge-view`, TASK-309; local mode); **not
            settled**: its look, buttons and keys may still change
            - three columns, ours (base branch) | result | theirs (head), whole files in aligned
              chunks of a three-way comparison of the index stages; one scroll; the base column on
              demand ("base", `zb`)
            - bands: what one side changed (blue), an open conflict (red), a resolved one (green);
              the gutter between a side and the result carries the band, with an arrow that takes
              that side (Alt+Left / Alt+Right)
            - per changed chunk in the result: take both, ours first or theirs first (Alt+Down /
              Alt+Up), combine line by line (Alt+C: the side that changed each line, both where
              both did), a suggestion when one exists, and back to the open conflict; "undo" steps
              back through picks and edits
            - tier 2, when the tool finder found Mergiraf: in the background after a file opens,
              Mergiraf merges its three sides by syntax tree (copies in the merge worktree's git
              dir, `mergiraf merge ... -p <file>`); the part of its result between a conflict's
              neighbours becomes that conflict's suggestion ("Mergiraf merged both sides by
              syntax"), taken like a pick; a file type it does not know, or a failure, gives none,
              silently; another file opened meanwhile drops the answer
            - tier 3 (an agent proposes): TODO, the hand-off to an agent session is not decided
            - "Meld", when the tool finder found Meld: opens the file's merge in Meld, ours | the
              base, which Meld merges itself where it can | theirs, saved into the file
              (`meld --auto-merge --output=<file> <ours> <base> <theirs>`, as git's mergetool
              does); the flags are passed only when Meld's `--help` lists them, and an old Meld
              without `--output` is refused with a message (it would open and never save); no
              Meld, no button (Settings → Git → Merge tools says where it looked)
            - the result is editable text; it is written to the file in the merge worktree a moment
              after each change; an open conflict keeps git's markers there, so add still refuses
            - the result keeps the file's line ending and its final newline, decided from the three
              sides: the base's, unless a side changed it, ours when both did; a file added on
              both sides takes ours; a missing side has no say
            - combine keeps what both sides agree on at the start and at the end once, then ours'
              middle, then theirs'; a run replaced by one line beside a change of its last line
              can show that change twice (pinned by a test)
            - tier 1 on open: chunks only one side changed, or both the same, are taken as they are
              ("safe", undoable); conflicts stay open; new merges use the zdiff3 conflict style
            - `]c` / `[c` and "next" / "previous" go from conflict to conflict
            - "auto commit": off at every start of Ops; on, a file with nothing open is added and
              the merge committed on `merge/<head>` once no file is left (never into base)
            - a file with no markers left (resolved in nvim) shows its whole result, editable
            - known gap: an edit made in nvim to a still conflicted file, outside its conflicts, is
              written over by the first pick here
          - add refuses a file that still has a line starting with `<<<<<<<` or `>>>>>>>`, or a
            `=======` line; the error names the file and the first marker line, and the file stays
            unresolved
          - "finish" (enabled once every file is added) completes the merge; "abort" throws it away
          - the merge steps (OpenSpec change `ops-merge-finish-split`, TASK-308; local mode only, the
            relay says it cannot yet); **not settled**: the buttons, their names and where they sit
            may still change, read this as the direction, not the final look
            - "commit" (beside "finish", once every file is added): commits the merge in its
              worktree on a branch `merge/<head>` and stops, so it can be tested there and fixes
              committed on top; base does not move, the view stays open
            - a committed merge shows "back into <head>", "merge into <base>" and "abort" (abort
              also deletes the branch)
            - "merge into <base>": fast-forwards base to `merge/<head>` and the commits on top, the
              same questions as Merge, then removes the worktree and the branch; refused while the
              folder has uncommitted changes
              - base moved meanwhile: refused, naming base's new commits (up to five); a red
                "Rebase" asks first and says what can be lost: the merge is made again on the new
                base with the resolution git recorded (rerere), the commits on top picked after
                it; an edit made in the merge outside the conflicted hunks is not carried over, and
                a merge started before resolutions were recorded conflicts again and is undone.
                Base is never merged into the branch
            - "back into <head>": a dialog with the three ways and their costs, Cancel changes
              nothing
              - Rebase <head> (the default): head's own commits and the fixes replayed onto base;
                a commit that conflicts stops in the conflict view ("continue" once its files are
                added, "stop" puts the folder back on the committed merge, head untouched)
              - Fast-forward: head moves to the merge; its history then holds base's work
              - Fixes only: only the commits on top of the merge go onto head; the conflict comes
                back at the next merge
              - refused up front when head moved since the merge started, is checked out here or
                in another worktree, or the folder has uncommitted changes
              - done: head moves (guarded by where it was), the worktree and `merge/<head>` go;
                it stops on head, base is not touched
            - "finish" stays as the one-click path (commit, then merge into base), likely to go later
            - a waiting merge that is committed is found by its branch, commits on top included;
              the waiting dialog names the branch and the commits on top, and Go on with it is
              offered after base moved too
            - Settings → Git → Merge worktrees: in the temp folder (default,
              `%TEMP%\nvimos-ops\<repo>\merge-<branch>`) or beside the main checkout
              (`<repo>-merge-<branch>`); merges in the older flat temp layout are still found; a
              folder beside the checkout that is no worktree of this repository is never deleted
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
          - enabled when both sides are picked and differ
          - asked first only when the rebase takes files git cannot give back: ignored files here
            where base has a file, or any replayed commit (one added and removed again in between)
            - the question names them; Cancel is the default; a new one while it is open stops
              the rebase; a relay that cannot list them (`rebase_overwrites`) is said so and asked
            - an untracked file that is not ignored, in such a place, refuses the rebase and is
              named (base's .gitignore could cover it halfway through)
            - "Rebase and merge" with head checked out here asks, refuses and rechecks the same
              way, in its own question
          - with Neovim, head is checked out first when it is not the current branch; unsaved buffers
            and uncommitted changes to tracked files refuse, and head must be a local branch
          - a conflict is undone (`rebase --abort`) and the error names the files
            - rerere on in your own git config: its earlier fixes are not accepted unseen, the files count
              as conflicts and the error says rerere had a fix for them (Merge in the same way)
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
