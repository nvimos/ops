# Verify run

- run: 2026-12-20 01:57
- exe: C:\Users\jazzo\ws\nvimos-ops-history-lanes-scroll\build\windows\x64\runner\Debug\ops.exe
- checkout: d1ab94c Rename final-spring report to final-sprint
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-420 | ops-history-lanes |    2/2 | the lanes exceed the view: dragging with the mouse pans them |

## verify-history-lanes-scroll: verified

- task and box: TASK-420, "the lanes exceed the view: dragging with the mouse pans them"
- proposal: ops-history-lanes
- run: 2026-12-20 01:57:24
- done: History (Alt+4), v to the Lanes view; dragged a pill in the middle of the pane left 200 px, then right 200 px
- expected: the pill moves left with the first drag and right again with the second
- happened:
  - panned, held: now -1087.35532226563, 1 try(ies) (expected the pill b12 moves left with the drag (was 198.044677734375))
  - back, held: now 335.382568359378, 1 try(ies) (expected the pill b2 moves right with the drag (was 228.982568359375))
- log:
  - 01:57:23 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9d054c1c/verify-history-lanes-scroll/repo  451 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the wheel (the key sender has no wheel token); dragging the scrollbar thumb; the pill tap and its menu after a drag
- keep or one-off: keep: with many branches the far columns are reachable only by panning, and a drag over the pills is easy to lose to their tap
- time: 11997 ms
- screenshot: ![verify-history-lanes-scroll-panned-9.png](verify-history-lanes-scroll-panned-9.png)
