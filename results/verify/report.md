# Verify run

- run: 2026-12-09 07:12
- exe: C:\Users\jazzo\ws\nvimos-ops\build\windows\x64\runner\Debug\ops.exe
- checkout: 36fae73 interactive: one retry when the window misses activation
- merged in: verify-planning-follows, from its own run (2026-12-09 07:05, a32e3d7)
- merged in: verify-no-console-window, from its own run (2026-12-09 06:50, 595a54d)
- merged in: verify-local-editor-missing and verify-local-editor-open, from their own run (2026-12-09 07:03, ce0ab2b)
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-142 | - |    1/1 | Changes, discard a hunk; drag over "Discard changes?" and the text below it; Ctrl+C |
| verified      | TASK-295 | ops-deadlines |    1/1 | the menu, the colours and the tooltips |
| verified      | TASK-242 | ops-polish-2026 |    3/3 | a commit message accepts `?` |
| verified      | TASK-241 | - |    2/2 | an address nobody listens on: the error shows, a recent entry reopens the old repo |
| verified      | TASK-294 | ops-deadlines |    2/2 | open Deadlines and say what to change |
| verified      | TASK-142 | - |    4/4 | the discard modal: Esc closes it; Cancel then Discard both work as before |
| verified      | TASK-293 | ops-deadlines |    2/2 | set and clear a date, then look at the file |
| verified      | TASK-242 | ops-polish-2026 |    3/3 | Repos: `?` and back; every mode with a search field: Shift+slash opens Help, `/` focuses the field |
| verified      | TASK-260 | ops-remote-branches |    3/3 | with an edited file: the switch asks stash or discard first |
| verified      | TASK-260 | ops-remote-branches |    3/3 | pick `origin/<branch>` with no local twin: detached checkout, the header says so at once |
| verified      | TASK-260 | ops-remote-branches |    3/3 | checked-out branch behind its upstream: the bar asks; Fast-forward updates the working tree |
| verified      | TASK-258 | ops-settings-search |    2/2 | `/` then `pdf` shows only the PDF setting; unticking it there works |
| verified      | TASK-258 | ops-settings-search |    5/5 | `/` then `pdf` shows only the PDF setting; a word only in a description finds the setting; Escape brings back the tab; a no-match query says so |
| verified      | TASK-290 | ops-ask-before-losing-work |    3/3 | ops-ask-before-losing-work, case 6: switch with a clean tree and an ignored file the target tracks |
| verified      | TASK-236 | ops-tasks-incremental-reload |    3/3 | with a filter typed, clicking through the facets moves the list at once while an agent edits tasks |
| verified      | TASK-210 | - |    1/1 | a control at the top of the window: the tooltip shows below the pointer, clear of it |
| verified      | TASK-303 | - |    4/4 | a case that sends each new token runs in a window and the status shows the effect |
| verified      | TASK-266 | ops-snappy-planning-churn |    3/3 | `make planning-churn dir=<a temp copy of nvimos-meta>` prints one line per toggled box, and Ops open on that copy follows each change |
| verified      | TASK-159 | purrage-local-git-backend |    2/2 | manual: no console window appears when opening a local folder |
| verified      | TASK-160 | purrage-local-git-backend |    2/2 | Settings, Editor: a command that does not exist; an open action shows "Could not start", nothing crashes |
| verified      | TASK-160 | purrage-local-git-backend |    1/1 | Tasks: a task's Open in editor button (and `o`) opens the file in nvim-qt |

## verify-142-copy: verified

- task and box: TASK-142, "Changes, discard a hunk; drag over "Discard changes?" and the text below it; Ctrl+C"
- done: Changes: `X` on a.txt, dragged from the title through the text, Ctrl+C
- expected: the clipboard holds both the title and the warning text
- happened:
  - copied, held: clipboard='Discard changes?All unstaged changes in a.txt. This can't be undone.' (expected the clipboard holds the title and the warning)
- not covered: the merge and archive modals; New task and New change; pasting elsewhere; a Neovim backend
- keep or one-off: keep: the title and text are one drag, and a SelectionArea that only covers one of them is easy to break
- time: 6611 ms
- screenshot: ![verify-142-copy-selected.png](verify-142-copy-selected.png)

## verify-change-due-menu: verified

- task and box: TASK-295, "the menu, the colours and the tooltips"
- proposal: ops-deadlines
- done: Tasks, clicked the Changes facet, opened demo change, clicked "No due date", Tomorrow
- expected: the proposal gains a Due: <tomorrow> line under Status
- happened:
  - dated, held: proposal='# demo change  Due: 2026-12-10 Status: To Do  ## Why  A change without a task.' (expected the proposal holds Due: 2026-12-10 under Status)
- not covered: the row's colour and its tooltip; the Today, End of month and typed choices; a task's due_date (TASK-293); a Neovim backend
- keep or one-off: keep: a proposal's date is a different line from a task's, written by the same menu
- time: 7820 ms
- screenshot: ![verify-change-due-menu-dated.png](verify-change-due-menu-dated.png)

## verify-commit-question-mark: verified

- task and box: TASK-242, "a commit message accepts `?`"
- proposal: ops-polish-2026
- done: Changes: `t` on the changed file, `cc`, typed why? key by key, Ctrl+Enter
- expected: a.txt staged; the field reads why? and Help does not open; a commit with the subject why? holds the change
- happened:
  - staged, held: staged: 'a.txt' (expected a.txt in the index)
  - typed, held: field='why?' mode='changes' focus='commit message' (expected the field reads why?, the mode is still Changes)
  - committed, held: subject='why?' HEAD:a.txt='my change' status='' (expected HEAD is why? with the change, the tree clean)
- not covered: the other boxes of TASK-242 (`?` and `/` in the search fields); the larger message window; the Commit button; other keyboard layouts than the one active during the run; a Neovim backend
- keep or one-off: keep: stage and commit end to end with real keys, and `?` depends on the keyboard layout, which widget tests only imitate
- time: 7973 ms
- screenshot: ![verify-commit-question-mark-message.png](verify-commit-question-mark-message.png)
- screenshot: ![verify-commit-question-mark-committed.png](verify-commit-question-mark-committed.png)

## verify-connect-error: verified

- task and box: TASK-241, "an address nobody listens on: the error shows, a recent entry reopens the old repo"
- done: Repos: Esc to the start screen, Tab to the address, ctrl+a, typed 127.0.0.1:1, Enter; Esc, Enter on the recent entry
- expected: the screen says "no Neovim listening on 127.0.0.1:1"; Enter on Recent opens the folder again with main
- happened:
  - error-shown, held: texts=Recent \| C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-0f5776cf/verify-connect-error/repo \| folder \| Folder of a git repository \| Open folder \| Connect to Neovim \| Start Neovim with the nvimos plugin listening, then retry. \| Retry \| Start Neovim \| Start nvim-qt \| Start headless \| Stop headless \| no Neovim listening on 127.0.0.1:1 \| nvim --listen 127.0.0.1:6666 :NvimosServe        (in a running Neovim) make nvim           (in the ops checkout) ssh -L 6666:127.0.0.1:6666 user@host   (supported remote) \| Start output shows here: the commands that run, and what they print. \| not connected (expected the screen says no Neovim is listening on 127.0.0.1:1)
  - reopened, held: statusRead=True branch='main' texts=Repos \| C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-0f5776cf/verify-connect-error/repo \| scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-0f5776cf/verify-connect-error/repo  154 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped \| Up \| Refresh \| Start \| Filter (/) \| …ata/Local/Temp/nvimos-interactive-0f5776cf/verify-connect-error/ \| repo \| Active Directory \| local (expected the recent entry reopened the folder on main)
- not covered: a remote address and its unencrypted badge; Retry; starting a Neovim from the screen; a Neovim backend
- keep or one-off: keep: the error is the only thing a person sees when the address is wrong, and reopening the recent entry is the way back
- time: 15565 ms
- screenshot: ![verify-connect-error-error.png](verify-connect-error-error.png)
- screenshot: ![verify-connect-error-reopened.png](verify-connect-error-reopened.png)

## verify-deadlines-facet: verified

- task and box: TASK-294, "open Deadlines and say what to change"
- proposal: ops-deadlines
- done: Tasks, clicked the Deadlines facet
- expected: the dated task is listed under Today and the undated task is not
- happened:
  - listed, held: texts=F \| Folio \| Inbox \| 0 \| Deadlines \| 1 \| Open tasks \| 2 \| To Do \| In Progress \| Needs Test \| Done \| Dropped \| All tasks \| Changes \| Specs \| Milestones \| Legacy notes \| Filter  / \| ID \| Title \| Due \| Today \| TASK-1 \| due soon \| 9 Dec \| local (expected the dated task is under Deadlines)
  - no-undated, held: texts=F \| Folio \| Inbox \| 0 \| Deadlines \| 1 \| Open tasks \| 2 \| To Do \| In Progress \| Needs Test \| Done \| Dropped \| All tasks \| Changes \| Specs \| Milestones \| Legacy notes \| Filter  / \| ID \| Title \| Due \| Today \| TASK-1 \| due soon \| 9 Dec \| local (expected the undated task is not listed)
- not covered: the count beside the facet; an overdue and a next-30 group; the rows' colours; a Neovim backend
- keep or one-off: keep: a deadline that does not appear where it is looked for is the same as no deadline
- time: 4377 ms
- screenshot: ![verify-deadlines-facet-deadlines.png](verify-deadlines-facet-deadlines.png)

## verify-discard-modal: verified

- task and box: TASK-142, "the discard modal: Esc closes it; Cancel then Discard both work as before"
- done: Changes: `X` on a.txt, Esc; `X` again, Tab to Cancel, Enter; `X` again, Tab to Discard, Enter
- expected: the question names a.txt and changes nothing; Esc and Cancel keep the edit; Discard reverts it
- happened:
  - asked, held: Discard (expected the question \)
  - esc-closes, held: changed='a.txt' a.txt='my change' (expected after Esc the edit is still there)
  - cancel-keeps, held: changed='a.txt' a.txt='my change' (expected after Cancel the edit is still there)
  - discard-does, held: changed='' a.txt='committed' (expected changed='' a.txt='committed')
- not covered: dragging over the dialog text and copying it with Ctrl+C; the merge and archive modals; a real mouse click on the buttons; a Neovim backend
- keep or one-off: keep: an Esc that closes a question and a Cancel that keeps work are cheap to break, and a Discard that does not discard is quiet
- time: 17422 ms
- screenshot: ![verify-discard-modal-question.png](verify-discard-modal-question.png)
- screenshot: ![verify-discard-modal-cancel-focused.png](verify-discard-modal-cancel-focused.png)
- screenshot: ![verify-discard-modal-discard-focused.png](verify-discard-modal-discard-focused.png)
- screenshot: ![verify-discard-modal-discarded.png](verify-discard-modal-discarded.png)

## verify-due-set-clear: verified

- task and box: TASK-293, "set and clear a date, then look at the file"
- proposal: ops-deadlines
- done: Tasks, opened task-1, clicked "No due date", Today; then the date, No date
- expected: the file gains due_date: '<today>', then loses the line
- happened:
  - dated, held: file='--- id: TASK-1 title: one status: To Do created_date: '2026-12-01' due_date: '2026-12-09' ---  ## Acceptance Criteria  - [ ] one step' (expected the file holds due_date: '2026-12-09')
  - cleared, held: file='--- id: TASK-1 title: one status: To Do created_date: '2026-12-01' ---  ## Acceptance Criteria  - [ ] one step' (expected the due_date line is gone)
- not covered: a date typed by hand in the dialog; a proposal's Due: line (TASK-295); colours and tooltips; a Neovim backend
- keep or one-off: keep: the menu is the only way to set the field, and a failed clear leaves a stale deadline
- time: 11566 ms
- screenshot: ![verify-due-set-clear-dated.png](verify-due-set-clear-dated.png)
- screenshot: ![verify-due-set-clear-cleared.png](verify-due-set-clear-cleared.png)

## verify-help-keys: verified

- task and box: TASK-242, "Repos: `?` and back; every mode with a search field: Shift+slash opens Help, `/` focuses the field"
- proposal: ops-polish-2026
- done: Repos, History, Add and Ignore, Tasks and Settings: typed ? twice, then / (Repos: ? twice as entered)
- expected: ? shows Help and ? again the mode it came from; / puts the keyboard in the mode's search field
- happened:
  - repos-question, held: both held (expected ? opens Help from Repos as entered, ? goes back)
  - modes-question, held: held in all four (expected ? opens Help from each mode's list, ? goes back)
  - modes-slash, held: held in all four (expected / focuses the search field in each mode)
- not covered: Shift+slash pressed in a field that has text; the commit message (verify-commit-question-mark); a Neovim backend
- keep or one-off: keep: depends on the keyboard layout, which widget tests only imitate
- time: 29219 ms
- screenshot: ![verify-help-keys-repos.png](verify-help-keys-repos.png)

## verify-key-tokens: verified

- task and box: TASK-303, "a case that sends each new token runs in a window and the status shows the effect"
- run: 2026-12-09 07:24:42
- done: Tasks, / for the filter, typed abc; home x; end y; left left z; right w; delete; page down, page up
- expected: the field reads xabc, xabcy, xabzcy, xabzcwy, then xabzcw, and still xabzcw after the page keys
- happened:
  - home-end, held: xabc, then xabcy (expected home puts the cursor before the first letter, end after the last)
  - left-right, held: xabzcy, then xabzcwy (expected left twice puts z before c, right once puts w after c)
  - delete, held: xabzcw (expected delete removes the letter after the cursor)
  - page-keys-accepted, held: xabzcw (expected the sender takes pagedown and pageup and the field is untouched)
- not covered: what Page Up and Page Down do in a list (only that the sender takes them); the tokens in a Neovim backend
- keep or one-off: one-off: retire once recorded in the task
- time: 11273 ms
- screenshot: ![verify-key-tokens-field.png](verify-key-tokens-field.png)

## verify-planning-follows: verified

- task and box: TASK-266, "`make planning-churn dir=<a temp copy of nvimos-meta>` prints one line per toggled box, and Ops open on that copy follows each change"
- proposal: ops-snappy-planning-churn
- done: Tasks mode open on a repository with three tasks; the case ticked a box, then toggled 14 random boxes 250-700 ms apart (seed 266), then renamed a task and added a task file, all on disk
- expected: after each step the tasks Ops holds (title, status, ticked and total boxes) match the files on disk, with no key pressed and no restart
- happened:
  - follows-tick, held: matched: one\|To Do\|acc=0/2\|ver=1/3 (expected task 1 shows one Verify box ticked after the file changed on disk)
  - follows-churn, held: all three matched (expected after 14 toggles every task in Ops matches its file)
  - follows-edit-and-add, held: 4 tasks, matched (expected task 2 renamed and Done, task 4 present)
- not covered: the tool tool/planning_churn.dart itself or its output lines (covered by test/planning_churn_test.dart); the frame times (make snappy-app); typing in the filter or moving the list while the files change; what the list rows look like, only the tasks Ops holds are read; a Neovim backend; a folder outside the repository
- keep or one-off: one-off: retire once the result is recorded in TASK-266
- time: 12324 ms
- screenshot: ![verify-planning-follows-before.png](verify-planning-follows-before.png)
- screenshot: ![verify-planning-follows-after-churn.png](verify-planning-follows-after-churn.png)
- screenshot: ![verify-planning-follows-after-edit.png](verify-planning-follows-after-edit.png)

## verify-no-console-window: verified

- task and box: TASK-159, "manual: no console window appears when opening a local folder"
- proposal: purrage-local-git-backend
- done: the folder as the command-line argument (the runner); then Changes, History and Add and Ignore opened in turn and 4 s left alone, a watcher thread looking for new console windows throughout
- expected: the manifest inside ops.exe says consoleAllocationPolicy detached; no console window (ConsoleWindowClass, Windows Terminal) appeared
- happened:
  - console-detached, held: policy 'detached' in C:\Users\jazzo\ws\nvimos-ops-ti4-159\build\windows\x64\runner\Debug\ops.exe (expected the manifest in ops.exe says consoleAllocationPolicy detached)
  - no-console-window, held: none seen (expected no console window of the app or its children)
- not covered: starting ops.exe from Explorer (the runner starts it from a console, which it then shares, so the policy is read from the exe, not seen at work); a window that showed and went before the case began (the app starts before the case does); opening a folder from the start screen; a console that is not a classic console or a Windows Terminal window; a Neovim backend (it starts Neovim in a console on purpose)
- keep or one-off: one-off: retire once recorded in the task
- time: 13166 ms
- screenshot: ![verify-no-console-window-add-and-ignore.png](verify-no-console-window-add-and-ignore.png)

## verify-local-editor-missing: verified

- task and box: TASK-160, "Settings, Editor: a command that does not exist; an open action shows "Could not start", nothing crashes"
- proposal: purrage-local-git-backend
- done: Settings pre-seeded with a command for a program that does not exist; Tasks, Down to the task, `o`
- expected: the notice bar says "Could not start"; the window is still there, in Tasks
- happened:
  - message, held: notice: 'Could not start Your choice: The system cannot find the file specified (at ../../../flutter/third_party/dart/runtime/bin/process_win.cc:593)' (expected a notice that starts with "Could not start")
  - still-running, held: exited=False mode='tasks' (expected the window is open and in Tasks)
- not covered: typing the command into the Settings field (it is pre-seeded in the saved state); the other open actions (a diff line, a palette entry); the message's look beyond the screenshot; a Neovim backend
- keep or one-off: one-off: retire once recorded in the task; the widget tests (local_editor_open_test) hold the same wiring
- time: 8353 ms
- screenshot: ![verify-local-editor-missing-task-selected.png](verify-local-editor-missing-task-selected.png)
- screenshot: ![verify-local-editor-missing-message.png](verify-local-editor-missing-message.png)

## verify-local-editor-open: verified

- task and box: TASK-160, "Tasks: a task's Open in editor button (and `o`) opens the file in nvim-qt"
- proposal: purrage-local-git-backend
- done: Settings pre-seeded with a stand-in editor command; Tasks, Down to the task, `o`
- expected: the stand-in editor was started once with the task file's absolute path and line 1
- happened:
  - editor-started, held: log: "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-f32e3485/verify-local-editor-open/repo/backlog/tasks/task-1 - one.md" 1  (expected one start with "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-f32e3485/verify-local-editor-open/repo/backlog/tasks/task-1 - one.md" and line 1)
- not covered: the Open in editor button (a mouse click); a real nvim-qt or VS Code; the Add and Ignore folder row; Ctrl+click (a new nvim-qt); a Neovim backend
- keep or one-off: one-off: retire once recorded in the task; the widget tests (editor_wiring_test) hold the same wiring
- time: 9255 ms
- screenshot: ![verify-local-editor-open-task-selected.png](verify-local-editor-open-task-selected.png)
- screenshot: ![verify-local-editor-open-after-o.png](verify-local-editor-open-after-o.png)

## verify-remote-checkout-dirty: verified

- task and box: TASK-260, "with an edited file: the switch asks stash or discard first"
- proposal: ops-remote-branches
- done: Changes, Shift+C, typed origin/feature, Enter; Enter on the question as it opened
- expected: a question "Switch to origin/feature?" listing a.txt, Cancel as the default; Enter keeps branch and edit
- happened:
  - asked, held: dialog='Switch to origin/feature? / 1 file has uncommitted changes that the checkout would overwrite: / ~ / a.txt / Cancel / Stash and checkout / Checkout and discard' branch='main' a.txt='my change' (expected the question "Switch to origin/feature?" naming a.txt, nothing changed yet)
  - cancel-is-default, held: the button with the keyboard: 'Cancel' (expected Cancel has the keyboard)
  - kept, held: branch='main' a.txt='my change' (expected branch='main' a.txt='my change')
- not covered: Stash and checkout; Checkout and discard; a file that changes while the question is open; a Neovim backend
- keep or one-off: keep: a remote checkout is a switch through a new path, and the quiet loss is the same one the branch switch guards against
- time: 8234 ms
- screenshot: ![verify-remote-checkout-dirty-question.png](verify-remote-checkout-dirty-question.png)

## verify-remote-detached-checkout: verified

- task and box: TASK-260, "pick `origin/<branch>` with no local twin: detached checkout, the header says so at once"
- proposal: ops-remote-branches
- done: Changes, Shift+C, typed origin/feature, Enter
- expected: HEAD is the remote commit, no local feature branch, a clean tree, and the header reads "detached at origin/feature"
- happened:
  - detached, held: HEAD='ce3457dbbb873f93098ba1dcea03eeea9ab07127' branch='' status='' (expected HEAD is the remote commit ce3457dbbb873f93098ba1dcea03eeea9ab07127, no branch is checked out, the tree is clean)
  - no-local-branch, held: local='' (expected no local feature branch was made)
  - header, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-0f5776cf/verify-remote-detached-checkout/repo \| detached at origin/feature \| Unified \| Split \| Merge \| branch, tag or sha \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected the header reads "detached at origin/feature")
- not covered: Track it and Ask (the settings and the naming dialog); a remote that is unreachable; a Neovim backend
- keep or one-off: keep: the remote branch path is new and a detach is the default that every pick takes
- time: 6505 ms
- screenshot: ![verify-remote-detached-checkout-detached.png](verify-remote-detached-checkout-detached.png)

## verify-remote-fast-forward: verified

- task and box: TASK-260, "checked-out branch behind its upstream: the bar asks; Fast-forward updates the working tree"
- proposal: ops-remote-branches
- done: Changes with a.txt edited, clicked Fast-forward, then Stash and fast-forward
- expected: the question names a.txt; after it, HEAD is origin/main and a.txt is the upstream text, with the edit stashed
- happened:
  - asked, held: dialog='Fast-forward main? / 1 file has uncommitted changes that the fast-forward would overwrite: / ~ / a.txt / Cancel / Stash and fast-forward / Fast-forward and discard' branch='main' a.txt='mine' stashes='' (expected the question "Fast-forward main?" names a.txt before the working tree is touched)
  - forwarded, held: branch='main' a.txt='upstream' stashes='stash@{0}: On main: nvimos: before fast-forwarding main' (expected HEAD is origin/main and a.txt is the upstream text)
  - kept-work, held: branch='main' a.txt='upstream' stashes='stash@{0}: On main: nvimos: before fast-forwarding main' (expected the edit is in a stash)
- not covered: Fast-forward and discard; a remote that cannot be fetched; a Neovim backend
- keep or one-off: keep: a fast-forward writes the working tree, and the stash is the only copy of the edit
- time: 6899 ms
- screenshot: ![verify-remote-fast-forward-question.png](verify-remote-fast-forward-question.png)
- screenshot: ![verify-remote-fast-forward-forwarded.png](verify-remote-fast-forward-forwarded.png)

## verify-settings-pdf-click: verified

- task and box: TASK-258, "`/` then `pdf` shows only the PDF setting; unticking it there works"
- proposal: ops-settings-search
- done: Settings, Files tab, `/` pdf, clicked "Draw the first pages of a PDF" twice
- expected: the choice turns on, then off, while the search stays
- happened:
  - turned-on, held: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| on \| local (expected the hint reads on)
  - turned-off, held: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| off: a sentence and an Open button \| local (expected the hint reads off again)
- not covered: the highlight of the matched word; a choice on another tab; a Neovim backend
- keep or one-off: keep: a search result that looks right but does not react is the worst of both
- time: 8999 ms
- screenshot: ![verify-settings-pdf-click-on.png](verify-settings-pdf-click-on.png)
- screenshot: ![verify-settings-pdf-click-off.png](verify-settings-pdf-click-off.png)

## verify-settings-search: verified

- task and box: TASK-258, "`/` then `pdf` shows only the PDF setting; a word only in a description finds the setting; Escape brings back the tab; a no-match query says so"
- proposal: ops-settings-search
- done: Settings: `l` to the Files tab, `/`, typed pdf, Esc; `/`, typed recycle, Esc; `/`, typed zzz, Esc
- expected: the field has the keys; only Preview shows for pdf; Delete shows for recycle; "No setting matches zzz"; Esc brings the Files tab back
- happened:
  - search-field, held: focus='settings search' (expected / puts the keyboard in the settings search field)
  - pdf-only, held: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| off: a sentence and an Open button \| local (expected only the Preview (PDF) setting shows)
  - tab-restored, held: texts=Settings \| Search settings \| Opening \| Files \| Git \| Window \| DELETE \| Where the Delete action of Add and Ignore puts a file. \| To the trash \| the Recycle Bin, the Trash \| For good \| no way back \| CONFIRM \| Whether Delete asks before it acts. \| Ask first \| a dialog names what goes \| At once \| no question \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| off: a sentence and an Open button \| local (expected Escape clears the query and the Files tab comes back)
  - description-word, held: texts=Settings \| Search settings \| FILES \| DELETE \| Where the Delete action of Add and Ignore puts a file. \| To the trash \| the Recycle Bin, the Trash \| For good \| no way back \| local (expected recycle (only in the Delete description) finds Delete and its choices)
  - no-match, held: texts=Settings \| Search settings \| No setting matches zzz \| local (expected a query with no match says "No setting matches zzz")
- not covered: clicking a choice while a search is active; the highlight of a matched word; `remote` finding the remote-branch settings until TASK-260 lands; a Neovim backend
- keep or one-off: keep: a search that leaves a setting out hides it from the only screen that sets it, and a tab that does not come back is easy to miss
- time: 15964 ms
- screenshot: ![verify-settings-search-pdf.png](verify-settings-search-pdf.png)
- screenshot: ![verify-settings-search-recycle.png](verify-settings-search-recycle.png)
- screenshot: ![verify-settings-search-no-match.png](verify-settings-search-no-match.png)

## verify-switch-ignored: verified

- task and box: TASK-290, "ops-ask-before-losing-work, case 6: switch with a clean tree and an ignored file the target tracks"
- proposal: ops-ask-before-losing-work
- done: Changes, Shift+C, typed the branch name, Enter; then Enter on the question as it opened
- expected: a question naming local.cfg with Cancel as the default button; Enter leaves branch and file as they were
- happened:
  - asked, held: dialog='Switch to feature? / 1 ignored file here is also in feature. Git writes over it and keeps no copy: local.cfg / Cancel / Switch and overwrite' branch='main' local.cfg='mine only' (expected the question "Switch to feature?" naming local.cfg, nothing changed yet)
  - cancel-is-default, held: the button with the keyboard: 'Cancel' (expected Cancel has the keyboard)
  - kept, held: branch='main' local.cfg='mine only' (expected branch='main' local.cfg='mine only')
- not covered: answering "Switch and overwrite"; a file that appears while the question is open; picking the branch with the mouse; a remote branch; a Neovim backend
- keep or one-off: keep: the quietest loss of the five (often a secrets or settings file), and the default button is only proven by a real Enter
- time: 10140 ms
- screenshot: ![verify-switch-ignored-question.png](verify-switch-ignored-question.png)

## verify-tasks-facets-reload: verified

- task and box: TASK-236, "with a filter typed, clicking through the facets moves the list at once while an agent edits tasks"
- proposal: ops-tasks-incremental-reload
- done: Tasks: clicked the Tasks facet, then Changes; back to Tasks, `/` TASK-1, rewrote the task title on disk
- expected: the facets change the list; the filtered row takes the new title without r
- happened:
  - facets, held: texts=F \| Folio \| Inbox \| 0 \| Deadlines \| Open tasks \| 2 \| To Do \| In Progress \| Needs Test \| Done \| Dropped \| All tasks \| Changes \| 1 \| Specs \| Milestones \| Legacy notes \| Filter  / \| status \| name \| modified \| created \| length \| priority \| number \| checks \| Pri \| ID \| St \| Title \| Checks \| TASK-1 \| alpha \| 0/1 \| TASK-2 \| beta \| local (expected Tasks shows the tasks, not the change)
  - filtered, held: texts=F Folio Inbox 0 Deadlines Open tasks 2 To Do In Progress Needs Test Done Dropped All tasks Changes 1 Specs Milestones Legacy notes Filter  / status name modified created length priority number checks Pri ID St Title Checks TASK-1 alpha 0/1 local (expected the filter leaves TASK-1 and hides TASK-2)
  - reloaded, held: texts=F Folio Inbox 1 Deadlines 0 Open tasks 2 To Do In Progress Needs Test Done Dropped All tasks Changes Specs Milestones Legacy notes Filter  / status name modified created length priority number checks Pri ID St Title Checks TASK-1 alpha renamed 0/1 local (expected the row takes the new title without r)
- not covered: a Neovim backend's watcher (this is the local backend); the spinner; a change file edited at the same time
- keep or one-off: keep: a watcher that stops reloading leaves a stale list, and clicking facets is the busiest Tasks path
- time: 8573 ms
- screenshot: ![verify-tasks-facets-reload-renamed.png](verify-tasks-facets-reload-renamed.png)

## verify-tooltip-hover: verified

- task and box: TASK-210, "a control at the top of the window: the tooltip shows below the pointer, clear of it"
- done: Settings, moved the pointer onto the Files tab
- expected: the tooltip "Delete, confirm, and the PDF preview." appears
- happened:
  - shown, held: texts=Settings \| Search settings \| Opening \| Files \| Delete, confirm, and the PDF preview. \| Git \| Window \| EDITOR \| In a local folder, files open here at their line: Open in editor, a diff line, a task file. \| nvim-qt \| "C:\Program Files\neovim-qt 0.2.19\bin\nvim-qt.exe" {file} \| VS Code \| "C:\Users\jazzo\AppData\Local\Programs\Microsoft VS Code\bin\code.cmd" {file} \| Vim \| "C:\tools\Shuttlecraft\usr\bin\vim.exe" {file} \| Neovim \| "C:\tools\Shuttlecraft\ucrt64\bin\nvim.exe" {file} \| gvim \| "A:\bin\gvim.bat" {file} \| Notepad \| notepad {file} \| Your own command, e.g.  code --goto {file}:{line} \| Save \| Test \| TERMINAL \| Started in a repository by its row in Repos. \| Windows Terminal \| C:\Users\jazzo\AppData\Local\Microsoft\WindowsApps\wt.exe \| Alacritty \| C:\Program Files\Alacritty\alacritty.exe \| PowerShell 7 \| C:\Program Files\PowerShell\7\pwsh.exe \| Windows PowerShell \| C:\windows\System32\WindowsPowerShell\v1.0\powershell.exe \| Command Prompt \| C:\windows\system32\cmd.exe \| FOLDERS \| What a repository folder opens in. \| File manager \| The editor \| local (expected the tooltip words are on screen)
- not covered: the 8 px distance and the below-the-pointer placement (judged by the screenshot); pointer sizes 1, 6 and 15; a fixed number in Settings; a Neovim backend
- keep or one-off: keep: the hover path is separate from the keyboard, and the tooltip may be the only explanation of an icon
- time: 3879 ms
- screenshot: ![verify-tooltip-hover-tooltip.png](verify-tooltip-hover-tooltip.png)
