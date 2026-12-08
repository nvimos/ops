<!-- vim: set nowrap fdm=marker: -->

# Plan: Repos mode

Part of [PLAN.md](../PLAN.md). This file owns the repository list and crawl, the Active Directory.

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
