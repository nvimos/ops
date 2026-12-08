<!-- vim: set nowrap fdm=marker: -->

# Plan: Add and Ignore mode

Part of [PLAN.md](../PLAN.md). This file owns the file list, its actions, the preview, the Ignore dialog and panes.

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
