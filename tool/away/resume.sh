#!/bin/sh
# One agent session. usage: sh tool/away/resume.sh <wet> <model> <effort> <max-runtime>
# wet != 1 prints the command and the prompt and runs nothing.
# The builder model is tried first (deepseek flash); when it fails (quota, tokens, protocol
# error, no output) the next model of the chain runs the same prompt: the free contributors.
# Every prompt is archived in .prompts/ and every attempt gets a row in away-progress.md.
wet=$1; model=$2; effort=$3; maxrt=$4
chain="$model opencode-go/iceman-contributor-free opencode-go/beam-contributor opencode-go/subq-savant-1.4-free"
run_id=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p doc-wip/away-runs
if [ "$wet" != "1" ]; then
  echo "DRY (use wet=1 to run): opencode run -m \"$model\" <prompt>; fallback: ${chain#* }"
  echo "--- prompt ---"; cat away-prompt.md; exit 0
fi
. tool/away/record.sh
sh tool/away/simulate.sh "$run_id"; st=$?
[ "$st" = 10 ] && exit 0
sim=doc-wip/away-runs/$run_id.sim.md
for m in $chain; do
  short=$(echo "$m" | sed 's#.*/##')
  pfile=doc-wip/away-runs/$run_id.$short.prompt
  printf 'You are %s; effort %s. Run id: %s. Budget at most %s; wrap up before the limit.\n%s\n===== SIMULATION (%s) =====\n%s\n' \
    "$m" "$effort" "$run_id" "$maxrt" "$(cat away-prompt.md)" "$sim" "$(cat "$sim" 2>/dev/null || echo none)" > "$pfile"
  arch=$(rec_prompt "builder" "$m" "away-resume-$run_id" "$pfile")
  log=doc-wip/away-runs/$run_id.$short.log
  if opencode run -m "$m" "$(cat "$pfile")" > "$log" 2>&1 && [ -s "$log" ]; then
    rec_done "$arch" "builder" "$m" "ok" "$log"; cat "$log"; exit 0
  fi
  rec_done "$arch" "builder" "$m" "**FAILED** (quota, tokens, protocol error or no output; log $log); next model" "$log"
  echo "away: $m failed (see $log); trying the next model" >&2
  printf '%s %s failed\n' "$(date -u +%FT%TZ)" "$m" >> doc-wip/away-runs/failed-models.log
done
sleep 120
exit 1
