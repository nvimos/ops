# CI test times and coverage

Each test job on `main` sends one JSON file about its run to a Cloudflare R2 bucket. A scheduled
workflow turns a period's files into a report in the same bucket. Code: `tool/ci_metrics.dart`,
`.github/workflows/test.yml` (record, send), `.github/workflows/test-reports.yml` (reports).

## Setup, once

This repository is public. The endpoint and the account id go into secrets only, never into a file,
a commit message, an issue or a log.

1. Cloudflare dashboard, R2: enable it and create a bucket. Leave public access off (no `r2.dev`
   address, no custom domain): a public bucket would publish every report.
2. R2, Manage API tokens, create a token: permission "Object Read & Write", applied to that one
   bucket only. Copy the Access Key ID, the Secret Access Key and the S3 endpoint
   (`https://<account id>.r2.cloudflarestorage.com`, no bucket name at the end).
3. Add the four repository secrets (GitHub, Settings, Secrets and variables, Actions), or run each
   command and paste the value when asked, so it stays out of the shell history:

   ```
   gh secret set R2_ACCESS_KEY_ID --repo nvimos/ops
   gh secret set R2_SECRET_ACCESS_KEY --repo nvimos/ops
   gh secret set R2_ENDPOINT --repo nvimos/ops
   gh secret set R2_BUCKET --repo nvimos/ops
   ```

4. Check it, after the next push to `main`: the step "send them to R2" of each test job says
   `uploaded ...`, and the bucket has files under `timings/`.
5. Check a report: `gh workflow run test-reports.yml -f period=weekly -f now=<a day next week>`
   reports the week that is running now. Then look under `reports/weekly/`.

Without the secrets the step says `skip-no-secrets upload` and the build is as before. A failed
upload is a warning on a green job. Workflows from forks get no secrets from GitHub. The test runs
that `release.yml` and `triage.yml` call get none either, and are not recorded.

## What is in the bucket

- `timings/YYYY/MM/DD/<run id>-<attempt>-<system>.json`: run, attempt, commit, branch, workflow,
  system, UTC time, total time, each test's suite, name, time and result, and on Linux the line
  coverage in total and per file
- `reports/weekly/<monday>.md`, `reports/monthly/<yyyy-mm>.md`, `reports/yearly/<yyyy>.md`, each with
  `-tests.csv`, `-suites.csv` and `-runs.csv`

Nothing deletes anything.

## Reading a report

Download it from the dashboard (R2, the bucket, `reports/`). The `.md` file has the lists to look
at; the CSV files have every test, suite and run, in milliseconds.

- Systems are never mixed: their times differ too much.
- Median and p95 count passed runs only. A failure's time is mostly a timeout.
- Total runtime is the time of the test run alone (not setup, not analyze), from runs that finished.
- A suite is a test file; its time is the sum of its tests, loading not counted.
- Flaky: the same test passed and failed on one commit and one system, such as a failed job that
  passed when run again. A test that passes on its own `retry:` shows as passed.
- Regressions compare a test's median with the period before.
- Coverage is lines only, and only of the files the tests load.

## Rotating the token

1. Create a new token for the one bucket (setup, step 2).
2. Replace `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY` (step 3).
3. Run `gh workflow run test-reports.yml` and see that it succeeds.
4. Delete the old token in the dashboard.

A leaked token: delete it first, then do the rest.

## Trying it without a bucket

```
dart tool/ci_metrics.dart write report=<flutter json report> out=<folder>
dart tool/ci_metrics.dart report data=<folder> out=<folder> period=weekly now=<a day next week>
```
