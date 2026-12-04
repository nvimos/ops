# Why did the three-platform release take so long to get green?

## The situation

The first CI run on Windows, Linux and macOS (2026-12-01, about 23:10) built all three platforms
at once. The first all-green run came about two hours later (01:10 on 12-02), and macOS kept
flickering for another hour after that (last fix 02:15). The builds were never the problem. Every
hour went to the tests, which had only ever run on Windows.

| Round | Result |
|---|---|
| first run | builds green (Windows, Linux, macOS); tests: Windows 1 red, Linux 26, macOS 32 |
| after the path and program fixes | Linux 3 red (watchers), macOS 2 red (`git rm`) |
| after the Linux watcher, rename and git fixes | all green |
| next push | macOS red again (planning watcher, timing) |
| two more rounds | macOS green with longer waits; full triage run green |

## What was wrong

1. **The code and the tests assumed Windows.**
   - Fixtures with `C:/repo`, `D:/notes`, `//host/share` and `nvim.exe`.
   - `Env` defaults to `isWindows: true`, so a test that built one without the flag got Windows rules on Linux.
   - Temp folders: macOS's `/var` is a link to `/private/var`, so paths git reported never matched.
   - Fixed by real-path temp folders, `exeName()`, and skipping the Windows-only tests with a reason
     naming TASK-245.

2. **A relay commit was not pushed.**
   - `pr_tags_test` failed on all four platforms, Windows included.
   - The relay's `git.tags()` existed only in the local `../nvimos-relay`; CI tests against its `main`.
   - The project rule in CLAUDE.md already says to push the relay first. I found it by looking at
     the failure, not before the push.

3. **A real app bug on Linux: no recursive file watching.**
   - `Directory.watch(recursive: true)` only sees the top folder on Linux, so the repo watcher never
     saw `.git/refs`, the index or a file in a subfolder. Four local-mode tests timed out on it.
   - `PlanningWatcher` already walked folders on Linux. Its comment said "not tried on Linux yet"
     and the December roadmap listed it as a platform seam. I did not look for it first and wrote a
     second copy inside `RepoWatcher`.
   - Fixed in two steps: the copy, then `TreeWatch`, the one class that knows the difference.
   - A second watcher bug: git writes `index.lock` and renames it to `index`, which Linux reports
     as one move event whose path is the lock file. The watcher ignored `.lock`. It now also reads the
     destination of a move.

4. **Test races that Windows hid.**
   - `TestNvim.start()` returned before Neovim listened or had loaded its plugins, so a test that
     connected at once got "connection refused". It now waits for `VimEnter`.

5. **macOS delivers file events differently.**
   - It replays the events of the fixture a test just made, and it delivers a burst in batches
     more than 60 ms apart. A burst of 30 writes came as two changes and a commit as two `git` events.
   - My first fix (a longer cap on the wait) did not help, because the cause was the gap between
     batches, not the cap. The second fix (waits four times longer on macOS, wait out the replay)
     passed three times in a row on a targeted run.
   - This one is the app behaving as designed, with tests that were too strict about timing.

6. **A newer git.** It no longer prints "use -f to force removal", so untracking a nested repository
   was never retried with `-f`. A real behavior bug, found only on macOS.

## What made it slow

- **No Linux or macOS machine.** The WSL distro would not start (its disk was on the missing H: drive).
  Every guess cost one CI round of 5 to 15 minutes. A full triage run is about 14 minutes.
- **I read failures one platform at a time.**
  - My first watcher cancelled the run at the first red job, which threw away the other platforms'
    results, twice. I cancelled a run I was about to read.
  - Logs were only readable after the whole run finished until I used the job-logs API
    (`gh api --allow-escape-sequences`). The poller also mis-parsed the first log format.
- **Fixes without reproduction.** The macOS planning-watcher fix was a guess, and the guess was wrong
  once.
- **Scope grew while it ran.** Four restructures of the workflows (rename to triage, tests before
  builds, drop Intel, caches, the manual release stage) each caused fresh runs.
- **Mistakes of mine that added work:**
  - the wrong claim that pub packages weren't cached (the Flutter action's `cache: true` does it);
  - commits with the wrong co-author line, which meant rewriting 24 commits and a force push.

## What would have been faster

- A first, throwaway run that collects all failures on all platforms before any fix is started.
- Reading the existing code (`PlanningWatcher`, the roadmap note) before writing a watcher fix.
- Pushing the relay before the first run.
- The targeted test run (`files`, `repeat`), which came at the end and should have come first.
- A real Mac for the file-event timing, or at least the targeted run from the start.
- Keeping the other platforms' results when one job fails.

## Still open

- TASK-245: which of the skipped Windows-only tests macOS and Linux need.
- The caches have not shown their saving yet; the first run only stores them.
- The optional release stage and the `production` approval have never run.
- No real machine has opened the dmg or run the AppImage.
