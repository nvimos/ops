#!/bin/sh
# Second opinion on one branch, by a model other than the builder. The reviewer rotates among
# the roster's free reviewers by the minute and skips the model named in $builder (the builder
# of the branch), so no model reviews its own work. Prompt and verdict are archived in .prompts/
# and logged in away-progress.md.
# usage: builder=<model> sh tool/away/review.sh <branch> [run id]
set -eu
br=${1:?usage: review.sh <branch> [run id]}
run_id=${2:-$(date -u +%Y%m%dT%H%M%SZ)}
. tool/away/record.sh
i=$(( $(date +%M | sed 's/^0*//; s/^$/0/') % 3 ))
m=
for k in 0 1 2; do
  case $(( (i + k) % 3 )) in
    0) c=opencode-go/subq-savant-1.4-free ;;
    1) c=opencode-go/iceman-contributor-free ;;
    2) c=opencode-go/beam-contributor ;;
  esac
  if [ "$c" != "${builder:-}" ]; then m=$c; break; fi
done
slug=$(echo "$m" | sed 's#.*/##')
out=doc-wip/away-runs/$run_id.review.$slug.md
mkdir -p doc-wip/away-runs
base=$(git merge-base main "$br" 2>/dev/null || echo main)
files=$(git diff --name-only "$base" "$br" | head -80 | tr '\n' ' ')
printf 'Review branch %s of this repo against main, read only: change no file, run no build or app. Use git diff %s..%s and read the files. Check: does each test prove what its task box says (not only that it runs), leftovers (temp folders, processes), the rules in CLAUDE.md and AGENTS.md of the repo (test cleanup, commit marks, no unrequested Makefile targets), flaky waits. Write at most 40 lines: findings ranked, each with file and line and why it fails; then verdict: ok | fix first. Changed files: %s\n' "$br" "$base" "$br" "$files" > "$out.in"
pf=$(rec_prompt "reviewer" "$m" "review-$br" "$out.in")
if timeout 600 opencode run -m "$m" "Your full task prompt is the file $(pwd)/$out.in. Read it completely first, then follow it exactly." > "$out" 2>&1 && [ -s "$out" ]; then
  rec_done "$pf" "reviewer" "$m" "ok" "$out"
else
  echo "(review failed or timed out: run again; the next call picks another model)" >> "$out"
  rec_done "$pf" "reviewer" "$m" "**FAILED** (timeout, quota or protocol error)" "$out"
fi
rm -f "$out.in"
echo "$out"
