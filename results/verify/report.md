# Verify run

- run: 2026-12-09 00:54
- exe: C:\Users\jazzo\ws\nvimos-ops\build\windows\x64\runner\Debug\ops.exe
- checkout: 2464a78 Merge branch 'PR-crawl-rules'
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-242 | ops-polish-2026 |    3/3 | a commit message accepts `?` |
| verified      | TASK-186 | purrage-local-git-backend |    2/2 | manual: `git commit` in a terminal shows up in Changes |
| verified      | TASK-290 | ops-ask-before-losing-work |    3/3 | ops-ask-before-losing-work, case 6: switch with a clean tree and an ignored file the target tracks |
| verified      | TASK-290 | ops-ask-before-losing-work |    3/3 | ops-ask-before-losing-work, case 4: switch with changes and an untracked file the target has |
| verified      | TASK-291 | ops-ask-before-losing-work |    4/4 | ops-ask-before-losing-work, case 7: stage, change again, ignore and untrack |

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
- time: 8762 ms
- screenshot: ![verify-commit-question-mark-message.png](verify-commit-question-mark-message.png)
- screenshot: ![verify-commit-question-mark-committed.png](verify-commit-question-mark-committed.png)

## verify-outside-commit: verified

- task and box: TASK-186, "manual: `git commit` in a terminal shows up in Changes"
- proposal: purrage-local-git-backend
- done: opened Changes with a.txt staged, then ran git commit from the runner; no key or click after that
- expected: a.txt leaves the status Changes shows within 15 s
- happened:
  - listed-before, held: files: [{"path":"a.txt","staged":true,"unstaged":false,"untracked":false}] (expected a.txt listed as staged)
  - left-after, held: files: [] (expected no file listed any more)
- not covered: the rows as drawn (the probe reads the status the list is built from; see the screenshots); History; a commit made while another mode is shown; a Neovim backend
- keep or one-off: one-off: the watcher has its own tests; this only shows once that the built app runs it
- time: 4654 ms
- screenshot: ![verify-outside-commit-before.png](verify-outside-commit-before.png)
- screenshot: ![verify-outside-commit-after.png](verify-outside-commit-after.png)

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
- time: 9741 ms
- screenshot: ![verify-switch-ignored-question.png](verify-switch-ignored-question.png)

## verify-switch-untracked: verified

- task and box: TASK-290, "ops-ask-before-losing-work, case 4: switch with changes and an untracked file the target has"
- proposal: ops-ask-before-losing-work
- done: Changes, Shift+C, typed the branch name, Enter; then Enter on the question as it opened
- expected: a question listing a.txt and notes.txt with Cancel as the default button; Enter leaves branch, both files and the stash list as they were
- happened:
  - asked, held: dialog='Switch to feature? / 1 file has uncommitted changes that the checkout would overwrite: / ~ / a.txt / 1 untracked file that feature has too: discarding overwrites it, and a stash does not keep it: / ? / notes.txt / Cancel / Stash and checkout / Checkout and discard' branch='main' a.txt='my change' notes.txt='mine only' stashes='' (expected the question "Switch to feature?" listing a.txt and notes.txt, nothing changed yet)
  - cancel-is-default, held: the button with the keyboard: 'Cancel' (expected Cancel has the keyboard)
  - kept, held: branch='main' a.txt='my change' notes.txt='mine only' stashes='' (expected branch='main' a.txt='my change' notes.txt='mine only' stashes='')
- not covered: "Checkout and discard" and "Stash and checkout"; a file that appears while the question is open; ignored files and case differences in the list; a Neovim backend
- keep or one-off: one-off: the same dialog and keys as verify-switch-ignored, and the list has real-git tests
- time: 9681 ms
- screenshot: ![verify-switch-untracked-question.png](verify-switch-untracked-question.png)

## verify-untrack-staged: verified

- task and box: TASK-291, "ops-ask-before-losing-work, case 7: stage, change again, ignore and untrack"
- proposal: ops-ask-before-losing-work
- done: Add and Ignore on a file with a staged version that differs from commit and disk: Shift+I, Enter, Esc; Shift+I again, Tab to the button, Enter
- expected: the question names the file; Enter and Esc change nothing; confirming writes the rule, untracks, and leaves the file on disk
- happened:
  - asked, held: dialog='Drop the staged version? / These files have a staged version that differs from both the last commit and the file on disk: a.txt Untracking drops that version. The files on disk stay as they are. / Cancel / Ignore and untrack' index='staged only' disk='on disk' .gitignore='<no file>' (expected the question "Drop the staged version?" naming a.txt, nothing changed yet)
  - enter-keeps, held: index='staged only' disk='on disk' .gitignore='<no file>' (expected after Enter: index='staged only' disk='on disk' .gitignore='<no file>')
  - cancel-keeps, held: index='staged only' disk='on disk' .gitignore='<no file>' (expected after Esc: index='staged only' disk='on disk' .gitignore='<no file>')
  - confirm-does, held: index='<not in index>' disk='on disk' .gitignore='# Purrage a.txt' (expected a.txt untracked, named in .gitignore, on disk as before)
- not covered: the row's eye button (mouse); several files at once; a staged file that was deleted; staging again while the question is open; a Neovim backend
- keep or one-off: one-off: the logic has real-git tests; keys add little after one look
- time: 11208 ms
- screenshot: ![verify-untrack-staged-question.png](verify-untrack-staged-question.png)
