You simulate one run of a coding agent, without doing its work. Below is the work prompt that
agent will get. Read it as that agent would, in this repo.

Do not change any file, run tests or builds, commit, or start programs. Look only: read files
(`away-tasks.md`, `doc-wip/away-last-run.md`, `CLAUDE.md`, backlog tasks and OpenSpec changes in
`../nvimos-meta`) and run read-only git commands.

Write at most 60 lines of plain Markdown:
1. Start check: what the cheap check finds, and whether the run would stop there.
2. Task: which box the agent should take next, and why (skipped boxes and why).
3. Steps: what it would read, build, test and commit, one line each.
4. Decisions: questions it should record instead of deciding.
5. Risks: what could go wrong, rules it could break, unclear instructions.
6. Expected report block (`away-report:`) at the end of the run.
7. Reflection: which instructions helped, which were unclear, one change you would make.
