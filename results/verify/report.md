# Verify run

- run: 2026-12-09 04:55
- exe: C:\Users\jazzo\ws\nvimos-ops\build\windows\x64\runner\Debug\ops.exe
- checkout: 0a91b03 interactive: a verify check for ? and / in the search modes
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-242 | ops-polish-2026 |    3/3 | a commit message accepts `?` |
| verified      | TASK-242 | ops-polish-2026 |    3/3 | Repos: `?` and back; every mode with a search field: Shift+slash opens Help, `/` focuses the field |
| verified      | TASK-290 | ops-ask-before-losing-work |    3/3 | ops-ask-before-losing-work, case 6: switch with a clean tree and an ignored file the target tracks |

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
- time: 8991 ms
- screenshot: ![verify-commit-question-mark-message.png](verify-commit-question-mark-message.png)
- screenshot: ![verify-commit-question-mark-committed.png](verify-commit-question-mark-committed.png)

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
- time: 29683 ms
- screenshot: ![verify-help-keys-repos.png](verify-help-keys-repos.png)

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
- time: 9627 ms
- screenshot: ![verify-switch-ignored-question.png](verify-switch-ignored-question.png)
