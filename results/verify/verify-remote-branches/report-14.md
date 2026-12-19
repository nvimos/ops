# Verify run

- run: 2026-12-19 14:13
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: 1516e7c tests: verify Settings search control, remote findings and clearing
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| could not run | TASK-299 | ops-unmerged-map-dirty-worktrees |    0/2 | make a worktree for a merged branch, change a file in it, open History > Unmerged: the branch is there with the mark; revert the change, reload: it is gone |

## verify-history-dirty-map: could not run

- task and box: TASK-299, "make a worktree for a merged branch, change a file in it, open History > Unmerged: the branch is there with the mark; revert the change, reload: it is gone"
- proposal: ops-unmerged-map-dirty-worktrees
- run: 2026-12-19 14:13:18
- done: History, `u` with the merged branch's worktree holding wip.txt; removed it, `r`
- expected: merged is on the map while the worktree is dirty, and gone after the reload
- happened:
  - no check ran
  - stopped: the map never listed the dirty merged branch (another interactive run is on this machine, pid 11116: without the lock it shares the keyboard)
- log:
  - 14:13:17 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-89d8e404/verify-history-dirty-map/repo  342 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the mark itself (a dot and a tooltip, judged by eye); an unmerged branch; an ignored file; a Neovim backend
- keep or one-off: keep: this is the near-loss that started the task, and a merged-branch cleanup is hard to undo
- time: 14657 ms
- screenshot: ![verify-history-dirty-map-stopped-14.png](verify-history-dirty-map-stopped-14.png)
