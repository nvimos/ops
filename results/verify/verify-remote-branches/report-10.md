# Verify run

- run: 2026-12-19 14:08
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: 77e69af tests: record the clean remote verify run
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-263 | ops-remote-branches |    3/3 | push to `origin/main` from elsewhere, open History: the new commit shows without a manual fetch |

## verify-history-remote-fetch: verified

- task and box: TASK-263, "push to `origin/main` from elsewhere, open History: the new commit shows without a manual fetch"
- proposal: ops-remote-branches
- run: 2026-12-19 14:08:40
- done: History opened on a repo where a peer pushed upstream change to origin and the m1 bare remote is missing
- expected: the graph shows upstream change, refs/remotes/origin/main is the peer commit, and the header note names m1 unreachable
- happened:
  - commit-shows, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-d281ce3e/verify-history-remote-fetch/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetched 14:08 · m1 unreachable \| 7 days \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| origin/main \| upstream change \| Verify Run \| 0m \| e27a9aa \| m1/mac-run/main \| first \| 8424a36 \| branch \| Author  Verify Run <verify@test.local>   2026-12-19 14:08 · 0m ago \| Commit   \| 8424a36b6ecb0e8e495640981e363ac1a90a2cbf \| FILES CHANGED · 1 \| A \| README.md \| +1 \| −0 \| + \| Line 1   +1 \| 1 \| base \| local (expected the graph shows upstream change without a manual fetch)
  - fetched, held: origin/main=e27a9aa peer=e27a9aa (expected the auto-fetch moved refs/remotes/origin/main to the peer commit)
  - m1-note, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-d281ce3e/verify-history-remote-fetch/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetched 14:08 · m1 unreachable \| 7 days \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| origin/main \| upstream change \| Verify Run \| 0m \| e27a9aa \| m1/mac-run/main \| first \| 8424a36 \| branch \| Author  Verify Run <verify@test.local>   2026-12-19 14:08 · 0m ago \| Commit   \| 8424a36b6ecb0e8e495640981e363ac1a90a2cbf \| FILES CHANGED · 1 \| A \| README.md \| +1 \| −0 \| + \| Line 1   +1 \| 1 \| base \| local (expected the header note names m1 as unreachable while origin fetched)
- log:
  - 14:08:39 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-d281ce3e/verify-history-remote-fetch/repo  257 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the real Mac asleep (m1 is a missing local bare remote); the 5-minute interval, hidden/off and older-relay cases (history_autofetch_test on the fake clock); a Neovim backend
- keep or one-off: keep: History fetches on its own now; a fetch that does not reach the graph or hides a failed remote is invisible
- time: 4441 ms
- screenshot: ![verify-history-remote-fetch-fetched-10.png](verify-history-remote-fetch-fetched-10.png)
