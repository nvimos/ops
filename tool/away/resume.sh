#!/bin/sh
# One agent session. usage: sh tool/away/resume.sh <wet> <model> <effort> <max-runtime>
# wet != 1 prints the command and the prompt and runs nothing.
wet=$1; model=$2; effort=$3; maxrt=$4
run_id=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p doc-wip/away-runs
if [ "$wet" != "1" ]; then
  echo "DRY (use wet=1 to run): opencode run -m \"$model\" <prompt>"
  echo "--- prompt ---"; cat away-prompt.md; exit 0
fi
sh tool/away/simulate.sh "$run_id"; st=$?
[ "$st" = 10 ] && exit 0
sim=doc-wip/away-runs/$run_id.sim.md
prompt="You are $model; effort $effort. Run id: $run_id. Budget at most $maxrt; wrap up before the limit. $(cat away-prompt.md)
===== SIMULATION by another model ($sim) =====
$(cat "$sim" 2>/dev/null || echo none)"
opencode run -m "$model" "$prompt" || true
