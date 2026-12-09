# Verify run

- run: 2026-12-09 07:03
- exe: C:\Users\jazzo\ws\nvimos-ops-ti4-160\build\windows\x64\runner\Debug\ops.exe
- checkout: ce0ab2b interactive: a run of one case keeps the other cases' screenshots
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-160 | purrage-local-git-backend |    2/2 | Settings, Editor: a command that does not exist; an open action shows "Could not start", nothing crashes |
| verified      | TASK-160 | purrage-local-git-backend |    1/1 | Tasks: a task's Open in editor button (and `o`) opens the file in nvim-qt |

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
