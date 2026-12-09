# Verify run

- run: 2026-12-09 07:19
- exe: C:\Users\jazzo\ws\nvimos-ops-ti5-303\build\windows\x64\runner\Debug\ops.exe
- checkout: d36f7b7 interactive: a run of one case keeps the other cases' screenshots
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-303 | - |    4/4 | a case that sends each new token runs in a window and the status shows the effect |

## verify-key-tokens: verified

- task and box: TASK-303, "a case that sends each new token runs in a window and the status shows the effect"
- done: Tasks, / for the filter, typed abc; home x; end y; left left z; right w; delete; page down, page up
- expected: the field reads xabc, xabcy, xabzcy, xabzcwy, then xabzcw, and still xabzcw after the page keys
- happened:
  - home-end, held: xabc, then xabcy (expected home puts the cursor before the first letter, end after the last)
  - left-right, held: xabzcy, then xabzcwy (expected left twice puts z before c, right once puts w after c)
  - delete, held: xabzcw (expected delete removes the letter after the cursor)
  - page-keys-accepted, held: xabzcw (expected the sender takes pagedown and pageup and the field is untouched)
- not covered: what Page Up and Page Down do in a list (only that the sender takes them); the tokens in a Neovim backend
- keep or one-off: one-off: retire once recorded in the task
- time: 11343 ms
- screenshot: ![verify-key-tokens-field.png](verify-key-tokens-field.png)
