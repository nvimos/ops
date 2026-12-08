# CI test times and coverage

Each test run on `main` keeps one JSON file per system as a release asset of this repository. A
scheduled workflow turns a period's files into a report, also a release asset. No account, secret or
branch is involved: the workflows use their own `GITHUB_TOKEN`. Code: `tool/ci_metrics.dart`,
`.github/workflows/test.yml` (record, and the `keep` job), `.github/workflows/test-reports.yml`.

The repository is public, so every file here can be downloaded by anyone.

## Where it is

- `ci-data-YYYY-MM`: the month's runs, `<day>-<run id>-<attempt>-<system>.json`: run, attempt,
  commit, branch, workflow, system, UTC time, total time, each test's suite, name, time and result,
  and on Linux the line coverage in total and per file
- `ci-reports`: `weekly-<monday>.md`, `monthly-<yyyy-mm>.md`, `yearly-<yyyy>.md`, each with
  `-tests.csv`, `-suites.csv` and `-runs.csv`

A release holds 1000 files; a full one is followed by `...-2`, `...-3`. These releases are
prereleases, never "Latest", and have nothing to install. Their tags arrive with a `git fetch`.

Recorded: pushes to `main` and the tests `release.yml` runs on `main`. Not recorded: other branches
and runs of named test files.

## Reading reports

On GitHub: Releases, `ci-reports`. Or:

```
gh release download ci-reports --repo nvimos/ops --pattern 'weekly-*' --dir <folder>
```

The `.md` file has the lists to look at; the CSV files have every test, suite and run, in
milliseconds.

- Systems are never mixed: their times differ too much.
- Median and p95 count passed runs only. A failure's time is mostly a timeout.
- Total runtime is the time of the test run alone (not setup, not analyze), from runs that finished.
- A suite is a test file; its time is the sum of its tests, loading not counted.
- Flaky: the same test passed and failed on one commit and one system, such as a failed job that
  passed when run again. A test that passes on its own `retry:` shows as passed.
- Regressions compare a test's median with the period before.
- Coverage is lines only, and only of the files the tests load.

## Querying the raw runs

```
gh release download ci-data-2026-12 --repo nvimos/ops --dir <data>
dart tool/ci_metrics.dart report data=<data> out=<out> period=weekly now=<a day next week>
jq -r '.timestamp + " " + .system + " " + (.total_ms|tostring)' <data>/*.json
```

A report on request, put into `ci-reports`:

```
gh workflow run test-reports.yml --repo nvimos/ops -f period=weekly -f now=<yyyy-mm-dd>
```

## Deleting data

Nothing is deleted by itself.

```
gh release delete ci-data-2026-12 --repo nvimos/ops --cleanup-tag --yes          # a month
gh release delete-asset ci-data-2026-12 <file name> --repo nvimos/ops --yes      # one run
gh release delete ci-reports --repo nvimos/ops --cleanup-tag --yes               # all reports
```

A deleted release is made again by the next upload. `--cleanup-tag` removes the tag on GitHub; a
clone keeps its copy until `git tag -d`.

## When nothing arrives

The `keep` job of a run on `main` says `uploaded ... to ci-data-...`, or why not in a warning. It
never fails the run. A report that cannot be fetched or stored does fail its workflow.
