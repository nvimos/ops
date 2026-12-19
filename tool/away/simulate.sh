#!/bin/sh
# Before a wet away-resume run: skip it when nothing changed, else let a cheap model
# simulate the run (read only) for the working agent to compare against.
# usage: sh tool/away/simulate.sh <run id>
# exit 10: nothing changed since the last run (skip the agent); 0: go on.
# Writes doc-wip/away-runs/<run id>.sim.md (untracked, doc-wip stays uncommitted).
run_id=${1:?usage: simulate.sh <run id>}
last=doc-wip/away-last-run.md
out=doc-wip/away-runs/$run_id.sim.md
sim_model=${sim_model:-opencode-go/subq-savant-1.4-free}
mkdir -p doc-wip/away-runs
if [ -f "$last" ]; then
  lh=$(sed -n 's/^ *head: *//p' "$last" | head -1 | tr -d '\r ')

  nx=$(sed -n 's/^ *next: *//p' "$last" | head -1 | cut -d' ' -f1 | tr -d '\r')
  h=$(git rev-parse HEAD); lf=$(git rev-parse -q --verify "$lh^{commit}" 2>/dev/null)
  if [ -n "$lh" ] && [ -n "$lf" ] && [ "$lf" = "$h" ] && [ -z "$(git status --porcelain away-tasks.md)" ] &&
     { [ "$nx" = blocked ] || [ "$nx" = idle ]; }; then
    echo "skip: nothing changed since the last run (head $lh, next: $nx)"
    exit 10
  fi
fi
{ cat tool/away/simulate.prompt.md; printf '\n===== WORK PROMPT =====\n'; cat away-prompt.md; } > "$out.in"
timeout 600 opencode run -m "$sim_model" "$(cat "$out.in")" > "$out" 2>&1 \
  || echo "(simulation failed or timed out)" >> "$out"
rm -f "$out.in"
echo "simulation: $out"
exit 0
