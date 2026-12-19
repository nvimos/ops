# Verify run

- run: 2026-12-10 23:24
- exe: C:\Users\jazzo\ws\nvimos-ops-merge-trials\build\windows\x64\runner\Debug\ops.exe
- checkout: 8f4c5f4 Merge branch 'main' into PR-merge-view-trials
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-310 | ops-merge-view-trials |    2/2 | the merge view in the window: merge, then Alt+C, and the saved backup.sh has main's source and both targets |

## verify-merge-view-combine: verified

- task and box: TASK-310, "the merge view in the window: merge, then Alt+C, and the saved backup.sh has main's source and both targets"
- proposal: ops-merge-view-trials
- run: 2026-12-10 23:25:00
- done: Pull request on feature against main, merge, Alt+C on the open conflict
- expected: the merge view opens with one conflict; after Alt+C backup.sh reads src=~/work, rsync to /mnt/nas, rsync to /mnt/usb
- happened:
  - view-open, held: worktree='C:/Users/jazzo/AppData/Local/Temp/nvimos-ops/repo/merge-feature' texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-ab589032/verify-merge-view-combine/repo \| feature \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 1 \| +1 −1 \| ~ \| backup.sh \| + \| − \| COMMITS \| d59a750 \| back up to the usb disk \| Merge feature into main: 1 file left \| commit \| finish \| abort \| nvim \| add \| previous \| next \| undo \| auto commit \| Meld \| ours: main \| result · 1 open \| theirs: feature \| set -e \| src=~/work rsync -a $src /mnt/nas \| → \| ← \| src=~/docs rsync -a $src /mnt/usb \| echo done \| The merge of feature into main stopped on a conflict in backup.sh. It waits in C:/Users/jazzo/AppData/Local/Temp/nvimos-ops/repo/merge-feature; main and your folder are as before \| open \| throw away \| local (expected a merge worktree exists and the view shows the conflict)
  - combined, held: backup.sh='set -e / src=~/work / rsync -a $src /mnt/nas / rsync -a $src /mnt/usb / echo done' focus=merge view (expected the saved result is set -e / src=~/work / rsync -a $src /mnt/nas / rsync -a $src /mnt/usb / echo done)
- log:
  - 23:24:59 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-ab589032/verify-merge-view-combine/repo  398 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
  - 23:25:18 The merge of feature into main stopped on a conflict in backup.sh. It waits in C:/Users/jazzo/AppData/Local/Temp/nvimos-ops/repo/merge-feature; main and your folder are as before
- not covered: the buttons by mouse, Open in Meld, Mergiraf suggestions, commit and the steps after
- keep or one-off: keep: the only check of the merge view in a window
- time: 21723 ms
- screenshot: ![verify-merge-view-combine-open-12.png](verify-merge-view-combine-open-12.png)
- screenshot: ![verify-merge-view-combine-combined-12.png](verify-merge-view-combine-combined-12.png)
