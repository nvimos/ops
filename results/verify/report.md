# Verify run

- run: 2026-12-09 07:24
- exe: C:\Users\jazzo\ws\nvimos-ops-ti5-303\build\windows\x64\runner\Debug\ops.exe
- checkout: fa90bde interactive: one run at a time on a desktop
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- WARNING, stale build: the build (2026-12-09 07:19) is older than windows\runner\win32_window.h (2026-12-09 07:22)
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-242 | ops-polish-2026 |    3/3 | a commit message accepts `?` |
| verified      | TASK-303 | - |    4/4 | a case that sends each new token runs in a window and the status shows the effect |

## verify-commit-question-mark: verified

- task and box: TASK-242, "a commit message accepts `?`"
- proposal: ops-polish-2026
- run: 2026-12-09 07:24:10
- done: Changes: `t` on the changed file, `cc`, typed why? key by key, Ctrl+Enter
- expected: a.txt staged; the field reads why? and Help does not open; a commit with the subject why? holds the change
- happened:
  - staged, held: staged: 'a.txt' (expected a.txt in the index)
  - typed, held: field='why?' mode='changes' focus='commit message' (expected the field reads why?, the mode is still Changes)
  - committed, held: subject='why?' HEAD:a.txt='my change' status='' (expected HEAD is why? with the change, the tree clean)
- not covered: the other boxes of TASK-242 (`?` and `/` in the search fields); the larger message window; the Commit button; other keyboard layouts than the one active during the run; a Neovim backend
- keep or one-off: keep: stage and commit end to end with real keys, and `?` depends on the keyboard layout, which widget tests only imitate
- time: 9263 ms
- screenshot: ![verify-commit-question-mark-message.png](verify-commit-question-mark-message.png)
- screenshot: ![verify-commit-question-mark-committed.png](verify-commit-question-mark-committed.png)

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
