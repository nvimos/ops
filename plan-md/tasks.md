<!-- vim: set nowrap fdm=marker: -->

# Plan: Tasks mode

Part of [PLAN.md](../PLAN.md). This file owns Backlog.md and OpenSpec: parsing, edits, lists, sorting, milestones, deadlines.

#### Tasks mode ("Project manager")

A Linear-style workspace for the repo's OpenSpec and Backlog.md files:
sidebar, issue list, detail panel from the right, inbox with
"Needs attention", requirement cards with Added/Modified/Removed pills,
no raw Markdown,
keyboard J/K/Enter/Esc/C and /.

- `tasks/parse.dart`, `tasks/markdown.dart`: pure Dart parsers with unit tests: Backlog.md task
  (YAML header, sections, checklists), OpenSpec change (proposal, tasks.md Build/Verify, design,
  spec deltas split on ADDED/MODIFIED/REMOVED/RENAMED), living spec, `index.tsv`.
- `tasks/workspace.dart`: loads the `backlog/`, `openspec/` files through the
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
  - an edit and the watcher read that races it: a read that started before the write finished is
    dropped, so the old text never comes back on screen; the edited value stays and holds without
    `r` (TASK-297, the write generation in `Workspace`)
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
  new tasks are written as `files.create`.
  - in local mode the move waits until none of the app's own reads or writes holds a planning file
    (`MoveLock`): Windows refuses to rename a folder with an open file in it
  - closing the local backend stops its planning reads and waits for them, so no file stays open
- UI: sidebar (Inbox, Deadlines, Tasks, Changes, Specs, Milestones), list with grouping,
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
    Reason; Specs: Requirement, Scenarios, Changes; Milestones:
    Milestone, Date, Changes, Done
  - a click on a label sorts by that column, ascending first; a click on the same label reverses;
    the sorted label is bold with its arrow; a short label's tooltip names the column
  - the columns a narrow row drops lose their label too; cells that had no fixed width (the task and
    date of a change, the counts of a spec, a milestone's date, count and progress) have one now
  - the label's sort is the list's sorter: the sort buttons show it (its word), and their cycle
    passes the column-only modes by
  - Inbox, Specs and Milestones had no sorting: they start "as listed" (the order they had)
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
    `tracking = ../nvimos-meta` (`~`, absolute, or relative to the repo root) and `project = ops`
  - the backend's `tracking.lua` reads it; `files.*`, the CLI and the planning watcher work in that folder
  - no `.nvimos`, or its folder is missing: the repo root, as before
  - Open in Neovim opens the file by its absolute path when the folder is outside the repo
- Project filter: several repos (the nvim config, the backend, this app) share one planning folder
  - a project tag is `project:<name>`, or a plain label listed as `projects: [...]` in
    `backlog/config.yml`; other labels are topics
  - a task belongs to the project when it names it, or names no project (shared)
  - `project_aliases: [away-team=away]` there gives a project another name
  - a `.nvimos` project that is neither listed nor used in a `project:` tag: a warning under the
    project pill, and in the Log
  - a change goes with its task; one without a task goes by the project tags in its header's
    `Tags:` line, and is shared when that names no project
  - the specs always show
  - on by default when `.nvimos` names a project; `a` or the pill in the Facets shows every project's tasks
  - the Facets header says "from <folder>" when the planning folder is outside the repo
  - new tasks get the `project:` label; task numbers count every project's tasks, so they don't collide
