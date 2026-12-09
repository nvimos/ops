# Retired checks

One-off verify cases that have answered their question. The runner reads `cases/` only, so nothing
here runs. A retired check stays 3 months, then is deleted (`verify-agent-work` in nvimos-meta).

| case                    | task     | retired    | delete after |
|-------------------------|----------|------------|--------------|
| verify-switch-untracked | TASK-290 | 2026-12-09 | 2027-03-09   |
| verify-untrack-staged   | TASK-291 | 2026-12-09 | 2027-03-09   |
| verify-outside-commit   | TASK-186 | 2026-12-09 | 2027-03-09   |

Their screenshots from the run of `2464a78` are here too, and are deleted with them.

To run one again, copy it back into `cases/`. `verify-untrack-staged` also needs `Get-IndexText`,
which left `verify.ps1` (`git show 2464a78:tool/interactive/verify.ps1` has it).
