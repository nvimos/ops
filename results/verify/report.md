# Verify run

- run: 2026-12-09 06:50
- exe: C:\Users\jazzo\ws\nvimos-ops-ti4-159\build\windows\x64\runner\Debug\ops.exe
- checkout: 595a54d interactive: verify case for no console window on opening a folder (TASK-159)
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-159 | purrage-local-git-backend |    2/2 | manual: no console window appears when opening a local folder |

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
