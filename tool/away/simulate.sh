#!/bin/sh
# Before a wet away-resume run: skip it when nothing changed, else produce a simulation of the
# run for the builder to reconcile with its own plan before it starts any task.
# usage: sh tool/away/simulate.sh <run id>
# exit 10: nothing changed since the last run (skip the agent); 0: go on.
# A simulation by the PM (doc-wip/away-runs/pm.sim.md, written by the Claude session) wins; it is
# moved to <run id>.sim.md. Otherwise a cheap model simulates read only. Both are recorded.
set -eu
run_id=${1:?usage: simulate.sh <run id>}
. tool/away/record.sh
last=doc-wip/away-last-run.md
out=doc-wip/away-runs/$run_id.sim.md
sim_model=${sim_model:-opencode-go/subq-savant-1.4-free}
mkdir -p doc-wip/away-runs
if [ -f "$last" ]; then
  lh=$(sed -n 's/^ *head: *//p' "$last" | head -1 | tr -d '\r ')
  nx=$(sed -n 's/^ *next: *//p' "$last" | head -1 | cut -d' ' -f1 | tr -d '\r')
  h=$(git rev-parse HEAD); lf=$(git rev-parse -q --verify "$lh^{commit}" 2>/dev/null || true)
  if [ -n "$lh" ] && [ -n "$lf" ] && [ "$lf" = "$h" ] && [ -z "$(git status --porcelain away-tasks.md)" ] &&
     { [ "$nx" = blocked ] || [ "$nx" = idle ]; }; then
    echo "skip: nothing changed since the last run (head $lh, next: $nx)"
    exit 10
  fi
fi
if [ -f doc-wip/away-runs/pm.sim.md ]; then
  mv doc-wip/away-runs/pm.sim.md "$out"
  rec_prompt "simulation by the PM (Claude session)" "claude-sonnet-5-5" "pm-simulation" "$out" > /dev/null
  rec_done "$(ls -t .prompts/*pm-simulation* | head -1)" "simulation (PM)" "claude-sonnet-5-5" "ok, used as given" "" "main session"
  echo "simulation (PM): $out"
  exit 0
fi
{ cat tool/away/simulate.prompt.md; printf '\n===== WORK PROMPT =====\n'; cat away-prompt.md; } > "$out.in"
pf=$(rec_prompt "simulation" "$sim_model" "simulation-$run_id" "$out.in")
if timeout 600 opencode run -m "$sim_model" "Your full task prompt is the file $(pwd)/$out.in. Read it completely first, then follow it exactly." > "$out" 2>&1 && [ -s "$out" ]; then
  rec_done "$pf" "simulation" "$sim_model" "ok" "$out"
  # keep the final answer, not the tool-call transcript: the builder's prompt file embeds it, and
  # the whole output was 29 KB once (the archive above has the full text)
  sed 's/\x1b\[[0-9;]*m//g' "$out" | awk '/^> build/{buf=""; next} {buf=buf $0 "\n"} END{printf "%s", buf}' | head -c 16000 > "$out.tmp"
  [ -s "$out.tmp" ] && mv "$out.tmp" "$out" || rm -f "$out.tmp"
else
  echo "(simulation failed or timed out)" >> "$out"
  rec_done "$pf" "simulation" "$sim_model" "**FAILED** (timeout, quota or protocol error; no simulation)" "$out"
fi
rm -f "$out.in"
echo "simulation: $out"
exit 0
