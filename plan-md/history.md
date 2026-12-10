<!-- vim: set nowrap fdm=marker: -->

# Plan: History mode

Part of [PLAN.md](../PLAN.md). This file owns the commit graph, commit detail and diff, range and filters.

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
- the view bar above the panes starts with History's four views, apart from the diff's Unified and
  Split (2026-12-09)
  - `v` steps through the views in the bar's order and round; the shown one's button is lit
  - **Graph**: the graph with the detail and diff
  - **Unmerged**: the map of the current branch and the local branches not merged into it (`u`; `u`
    or Esc goes back)
    - the branches are what `git branch --no-merged <current>` lists, siblings included; each sits
      under the nearest other unmerged branch in its history, else under the current branch, so a
      branch still shows after the current branch moved past its fork point; the graph's "stacked
      on" hint plays no part
    - a node's tooltip counts the commits it has over its parent (`<parent>..<branch>`)
    - branches whose tip was not loaded cannot be placed: the legend, and the empty state too,
      say how many sit elsewhere
  - **Worktrees** (`T`; Esc or `T` goes back; OpenSpec change `ops-history-lanes`): a table of
    every worktree of this repository, as one overlapping the Crawler mode but limited to this
    repository's git
    - left column the branch as a pill, coloured as in the graph (the default branch in the accent;
      a detached HEAD is a muted `detached <hash>` pill); right column the folder, in muted
      monospace; all the text of the table can be selected
    - each row is a button: hover look, the pointing hand over the whole row (also over its text,
      which would show the I-beam inside the selection area), a tooltip; a click makes that
      worktree the open folder (`Session.openFolder`, local backend), so this is where the
      worktree is switched. The open one has the accent bar. With Neovim a click says it needs the
      local backend (Repos starts a Neovim there); a folder that cannot be opened shows the error
    - the main checkout first, then the linked ones by branch name, those without a branch last
    - from `git worktree list --porcelain` in both backends (`RepoBackend.worktrees`, the relay's
      `nvimos.git.worktrees`); a failed read shows the error and Retry, an older relay too
  - **Lanes** (`L`; Esc goes back, `u` goes to the map; OpenSpec change `ops-history-lanes`): the
    default branch and every local branch not merged into it, as stacks; a sketch by the user
    (2026-12-10) gave the shape
    - only the branch's pill, as the graph draws it (no card, no summary in the row); what it sits
      on, its commit count and age are in the pill's tooltip
    - the direction is the graph's: newer above older. The default branch is the trunk at the
      bottom left; a **stack** is a column, one vertical line through its pills, the oldest at the
      bottom, each branch stacked on the one below. A branch off a merged branch hangs on the
      default branch
    - a branch with more than one child continues its column through the newest child; each other
      child **forks**: a line leaves the parent's pill sideways, turns up with a rounded corner
      and rises in a column of its own to the right. The default branch's newest child is the
      column right above it, its other children fork at its height
    - the forks of a stack get their columns from its top pill downwards, so a lower fork's line
      passes beneath the higher ones: no line crosses another. The colour of a line is its
      branch's
    - a click on a pill toggles its width: a name cut with an ellipsis shows whole (drawn over its
      neighbours, centred on the column's line), a second click cuts it again
    - a right click on a pill (not the base's) opens a menu with **Merge into <its parent>**: the
      same merge as Merge in the Pull request mode, with the same checks and questions (an unsaved
      buffer on a merged file, my edits in the files it changes, a base that moved and the rebase
      beside the checkout, a merge that waits, a conflict); no extra confirmation, the menu item is
      the choice. Afterwards the history and the lanes load again, and the merged branch is gone
    - a pill whose branch is checked out in a linked worktree (not the main checkout; the tooltip
      names the folder) also has **Detach worktree** (the base's too): `git checkout --detach`
      there, so the branch is free to be merged into or checked out elsewhere (git refuses a merge
      into a branch another worktree holds); the files and changes stay. A worktree with
      uncommitted work asks first (what a `pub get` leaves, `pubspec.lock`, `generated_plugin*`,
      `.flutter_tool_state`, does not count): that work belongs to no branch afterwards, which
      TASK-299 names as the danger of a cleanup. When that cannot be read it asks too
    - the colours are the graph's: the default branch takes the accent, the others a palette colour
      from a hash of the name, so a branch has the same colour in every load and launch
    - it shares the load with the map, so it opens as fast as the map does
  - the shown view is lit; on the map and the lanes Unified and Split are dimmed, they have no diff
  - on the map each branch's name is under its dot, at most 16 characters (a longer one is cut,
    the 16th an ellipsis `…`); the dot and the label share one tooltip with the full name first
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
