<!-- vim: set nowrap fdm=marker: -->

# Plan: Testing without hands

Part of [PLAN.md](../PLAN.md). This file owns the visual pass, interactive, snappy and Mac checks.

## Testing without hands

_not strictly normative_

- the manual pass (Phase 1 of `working WIP continue.md`) has a machine half: `make test-widgets`
  (`tool/visual_pass_test.dart`) opens the real window over a throwaway repository through the local
  backend, presses the real keys, clicks with the real mouse, checks what the screen says and saves
  a PNG of every step in `out/visual`, with `shots.md` naming the Phase 1 item each one stands for
  - a widget test, not a golden test: the checks are ordinary expectations, so a font or a colour
    cannot turn it red; the ONGs are evidence, not a pixel contract
  - about 45 seconds, nothing built, no window on the desktop, no user, no Neovim (a file written
    outside the app is the same watcher event a Neovim write is)
  - what a screen cannot show stays with the user: the window's own chrome and the exe's icon (the
    `GCL_HICON` reading settles those), the feel of a mode, the log of a `make live` run
  - the shots are drawn with the machine's fonts, but text whose style carries no family of its own
    (tooltip bubbles, some `TextButton` labels) comes out as `flutter test`'s square glyphs
- its print-true twin is `make shots-live` (`tool/shots_live.ps1`): starts the built exe (so `make
  dev` first), captures the real window with `PrintWindow` - frame, title bar, icon, real fonts -
  and optionally walks a few modes with `modes=1,5` (Alt+<n> then Enter). No assertions, and it
  takes the keyboard for that walk, so it answers "how does it look", not "is it right"
- real Win32 focus (live `gi`, Escape then Alt+[/]): `make test-interactive` (`tool/interactive/`),
  not part of `make test`; needs `make dev` and AutoHotkey v2
  - one running app for all cases; before each it is put back to a known state without a restart
    (dialogs closed, nothing to go back to, Pull request, the shell has the keys)
- responsiveness is checked on real loads, not on toy repositories (`make snappy`, `make
  snappy-app`; build details in CLAUDE.md)
  - the Tasks mode on a snapshot of the planning repository
  - Changes, Add and Ignore and Pull request on a fixture of a busy home folder: about 1,500 rows,
    nested repositories, and a branch of 30 commits for Pull request (TASK-252)
  - the gate is what an interaction rebuilds (a cursor step redraws the rows it changes, not the
    list); the profile app holds each interaction to one frame (16.7 ms) against a baseline
  - each `make snappy-app` run appends key p90s to `%APPDATA%/nvimos/snappy-app/history.tsv` (local
    trail; not git); full run JSON beside it; baseline in the repo is the bar only
  - what is known to be over: Changes and Pull request still rebuild their file tree per step, and
    a stage in Changes and a move in Pull request take several frames in a profile build (the
    follow-up of TASK-251)
  - later: a long history for History, and repositories the size of Unreal Engine and PHP (OpenSpec
    change `ops-support-big-repos`, Q1 2027)
- a Mac runs the checks beside the Windows machine (OpenSpec change `ops-mac-runner`, TASK-255,
  2026-12-03): `make mac-snappy` pushes the branch to it and runs the snappy checks there while work
  goes on here; `dirty=1` takes the uncommitted changes too
  - the Mac can be reset at any time, so `make mac-bootstrap` sets it up from nothing and does
    nothing when it is already set up; build details in CLAUDE.md
  - the aim is an app that stays snappy on hardware slower than the Mac (an M1 Pro, much faster
    than the Windows machine): the Mac gets stricter time budgets of its own (TASK-256, to do)
  - later: the whole suite, a macOS build, and the profile app (`snappy-app`) on the Mac
  - the local models on the Mac (`make mac-ollama`) are machine setup, not part of Ops; they live
    in this repository only until they find a home of their own
