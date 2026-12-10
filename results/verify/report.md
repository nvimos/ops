# Verify run

- run: 2026-12-09 07:05
- exe: C:\Users\jazzo\ws\nvimos-ops-ti4-266\build\windows\x64\runner\Debug\ops.exe
- checkout: a32e3d7 interactive: a run of one case keeps the other cases' screenshots
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-266 | ops-snappy-planning-churn |    3/3 | `make planning-churn dir=<a temp copy of nvimos-meta>` prints one line per toggled box, and Ops open on that copy follows each change |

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
