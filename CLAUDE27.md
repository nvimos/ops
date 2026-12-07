# Building with agents: verification first

This file keeps future work aware of the concepts outlined here.
Most of them are sound, and we expect to converge on them eventually.

Concepts from "SpaceX Engineer Explains: The New Rules of Building with AI" (Nate Herk, summarising
a talk by Lauren Tan and others), <https://www.youtube.com/watch?v=M7DZS0WnrGA>. Added 2026-12-07.
`CLAUDE.md` wins where the two disagree.


## The idea

- Producing plausible code is cheap now; knowing whether to trust it is not
  - most of the effort goes into verification (the speakers put it at about 70% of tokens)
  - something other than the user's eyes does most of the checking

## Five rules

- Done means proven: show that it works before saying it is finished
  - say what the proof is for this change; "all tests pass" alone says little
  - say what good looks like, not only that nothing crashed
  - report what was not checked
- Use it like a user: drive what was built the way a person would
  - tests and type checks do not prove the change does what was meant
  - open the app, use the keys and clicks, look at the result
  - save the steps that worked, so the next check runs the same way
  - evidence comes back with the work: screenshots, a recording, real output
  - here: `make test-widgets`, `make test-interactive`, `make shots-live`, `make snappy-app` —
    deterministic, scripted; not one-off computer-use or a manual live click that nobody can re-run
- The builder does not grade: someone else judges the work
  - agents grade their own work too kindly
  - review in a fresh context that never saw the reasoning behind the change; a second model
    catches other things
  - green is not proof: a test that only repeats the code back proves nothing
  - the same holds for prose: a fresh reader flags claims with nothing behind them
- One-way doors get the attention: match the checking to what cannot be undone
  - sending, deleting, paying, publishing: a human look or a hard block
  - prefer the reversible form (archive, not delete)
  - reversible changes can be left to the automated checks
  - a throwaway prototype needs far less
- Every correction becomes a check: don't only add a line to an instruction file
  - a line can be read and skipped; a check passes or fails every time
  - when the same mistake comes back, write the test or lint that fails on it
  - break the thing on purpose once, to see the check go red
  - done often enough, there is less and less left to review

## Further practices

- Feature map: a list of every feature as the user sees it, so "that thing in the left sidebar" needs
  no guessing
- Release walk: on each release an agent uses the whole app like a user, finds bugs and opens fixes;
  only safe on top of solid checks
- Watch the outcomes while volume grows
  - share of changes reverted
  - startup, typing and switching stay as fast or get faster
- Judges for taste: a model told what the user counts as good can check subjective criteria
- Code comments: the speaker's team banned nearly all of them, because agents wrote excuses in them
  - recorded as their practice, not adopted here
- A weak inner loop automated only produces more bad work, at more cost

## Ops checks that match these rules

Named Make targets so an agent (or a person) re-runs the same proof:

| Rule | Target | What good looks like |
|------|--------|----------------------|
| Done means proven | `make verify-maintain` | `analyze` clean (aside from known infos) + maintainability pack green |
| Narrow packs | `make test-focus`, `make test-parity`, `make key-drift`, `make test-maintain` | the named files pass at concurrency=1 (`test-maintain` temporary until after release26) |
| Use it like a user | `make test-widgets` | keys/clicks through the Shell; assertions hold; PNGs in `out/visual/` |
| Real Win32 focus | `make test-interactive` | built `ops.exe` + AHK; cases in `tool/interactive/cases/`; not in `make test` / CI yet |
| Print-true window | `make shots-live` | after `make dev`; evidence only, no assertions |
| Snappy | `make snappy` / `make snappy-app` | responsiveness gates |

Computer-use / ad-hoc live clicking is not a substitute for the rows above. When a shot or pack
fails on a settle race, fix the wait in the test (every correction becomes a check), do not paper
over it with "rerun until green".
