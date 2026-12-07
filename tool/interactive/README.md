# Interactive tests (real window)

Drive the built `ops.exe` with real Win32 focus and key events. These catch bugs that
widget tests miss (Directories `gi`, Escape then Alt+[/]).

- **Not** part of `make test`, `make test-maintain`, or CI for now.
- Run: `make test-interactive` (needs `make dev` first, or pass `exe=`).
- Per-case timeout: **20s** default (`interactive_timeout=30` to raise). Startup wait is separate (45s).
- Takes the keyboard for a few seconds; run from a console you can leave alone.
- Add a case: drop `cases/<name>.ps1` that defines `Run-Case` (see existing cases).
- Keys go through AutoHotkey v2 (`ahk/keys.ahk`) so WinActivate can take the foreground.
- The runner sets `OPS_INTERACTIVE=1`; `InteractiveProbe` writes `focus` + `mode` to a
  status JSON. Flutter’s UIA tree alone is only `FLUTTERVIEW`, so cases assert on that file.

Temporary: `make test-maintain` stays until after release26, then drop it in favour of
narrower packs + this suite + `make test-widgets`.
