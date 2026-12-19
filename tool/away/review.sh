#!/bin/sh
# Second opinion on one branch, by a model other than the builder. The reviewer rotates among
# the roster's free reviewers by the minute, so no model reviews everything.
# usage: sh tool/away/review.sh <branch> [run id]
# Writes doc-wip/away-runs/<run id>.review.<model>.md and prints its path. Read only: the
# reviewer is told not to edit; the builder fixes real findings and records the rest.
br=${1:?usage: review.sh <branch> [run id]}
run_id=${2:-$(date -u +%Y%m%dT%H%M%SZ)}
set -- opencode-go/subq-savant-1.4-free opencode-go/iceman-contributor-free opencode-go/beam-contributor
i=$(( $(date +%M | sed 's/^0*//; s/^$/0/') % 3 + 1 ))
eval "m=\${$i}"
slug=$(echo "$m" | sed 's#.*/##')
out=doc-wip/away-runs/$run_id.review.$slug.md
mkdir -p doc-wip/away-runs
base=$(git merge-base main "$br" 2>/dev/null || echo main)
diff=$(git diff --stat "$base" "$br" | tail -40)
timeout 600 opencode run -m "$m" "Review branch $br of this repo against main, read only: change no file, run no build or app. Use git diff $base..$br and read the files. Check: does each test prove what its task box says (not only that it runs), leftovers (temp folders, processes), rules in CLAUDE.md (cleanup in tests, no dart format reflow, no Makefile targets, commit marks), flaky waits. Write at most 40 lines: findings ranked, each with file and line and why it fails; then 'verdict: ok | fix first'. Changed files: $diff" > "$out" 2>&1 \
  || echo "(review failed or timed out: try the next model)" >> "$out"
echo "$out"
