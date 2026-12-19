#!/bin/sh
# One agent session. usage: sh tool/away/resume.sh <wet> <model> <effort> <max-runtime>
# wet != 1 prints the command and the prompt and runs nothing.
# The builder model is tried first (deepseek flash); when it fails (quota, tokens, protocol
# error, no output) the next model of the chain runs the same prompt: the free contributors.
wet=$1; model=$2; effort=$3; maxrt=$4
chain="$model opencode-go/iceman-contributor-free opencode-go/beam-contributor opencode-go/subq-savant-1.4-free"
run_id=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p doc-wip/away-runs
if [ "$wet" != "1" ]; then
  echo "DRY (use wet=1 to run): opencode run -m \"$model\" <prompt>; fallback: ${chain#* }"
  echo "--- prompt ---"; cat away-prompt.md; exit 0
fi
sh tool/away/simulate.sh "$run_id"; st=$?
[ "$st" = 10 ] && exit 0
sim=doc-wip/away-runs/$run_id.sim.md
for m in $chain; do
  prompt="You are $m; effort $effort. Run id: $run_id. Budget at most $maxrt; wrap up before the limit. $(cat away-prompt.md)
===== SIMULATION by another model ($sim) =====
$(cat "$sim" 2>/dev/null || echo none)"
  log=doc-wip/away-runs/$run_id.$(echo "$m" | sed 's#.*/##').log
  if opencode run -m "$m" "$prompt" > "$log" 2>&1 && [ -s "$log" ]; then cat "$log"; exit 0; fi
  echo "away: $m failed (see $log); trying the next model" >&2
  printf '%s %s failed\n' "$(date -u +%FT%TZ)" "$m" >> doc-wip/away-runs/failed-models.log
done
sleep 120
exit 1
