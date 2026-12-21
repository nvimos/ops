#!/bin/sh
# One agent session. usage: sh tool/away/resume-rotate.sh <wet> <last-resort model> <effort> <max-runtime>
# The builder is one of the free contributor models (oc3), rotated per run by the number of builder
# rows in away-progress.md; the next two follow as fallbacks, then the last-resort model
# (deepseek flash). Output streams to the away log through tee, so `away tail` shows it live.
# Every prompt is archived in .prompts/ and every attempt gets a row in away-progress.md.
set -eu
wet=$1; last=$2; effort=$3; maxrt=$4
oc3="opencode-go/iceman-contributor-free opencode-go/beam-contributor opencode-go/subq-savant-1.4-free"
n=$(grep -c '| builder |' away-progress.md 2>/dev/null || true); n=${n:-0}
i=$((n % 3)); chain=
for k in 0 1 2; do
  case $(( (i + k) % 3 )) in
    0) c=opencode-go/iceman-contributor-free ;;
    1) c=opencode-go/beam-contributor ;;
    2) c=opencode-go/subq-savant-1.4-free ;;
  esac
  chain="$chain $c"
done
chain="${chain# } $last"
# A hard cap for one builder attempt, an hour past the budget it is told. The external
# `away add --timeout` is the other one; a manual `make away-resume wet=1` has none.
to_secs() { case $1 in *h) echo $(( ${1%h} * 3600 ));; *m) echo $(( ${1%m} * 60 ));; *s) echo ${1%s};; *) echo "$1";; esac; }
cap=$(( $(to_secs "${maxrt:-3h}") + 3600 ))
run_id=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p doc-wip/away-runs
if [ "$wet" != "1" ]; then
  echo "DRY (use wet=1 to run): builder ${chain%% *} (oc3, rotated); then: ${chain#* }"
  echo "--- prompt ---"; cat away-prompt.md; exit 0
fi
. tool/away/record.sh
st=0; sh tool/away/simulate.sh "$run_id" || st=$?
if [ "$st" = 10 ]; then exit 0; fi
sim=doc-wip/away-runs/$run_id.sim.md
for m in $chain; do
  short=$(echo "$m" | sed 's#.*/##')
  pfile=doc-wip/away-runs/$run_id.$short.prompt
  printf 'You are %s; effort %s. Run id: %s. Budget at most %s; wrap up before the limit.\n%s\n===== SIMULATION (%s) =====\n%s\n' \
    "$m" "$effort" "$run_id" "$maxrt" "$(cat away-prompt.md)" "$sim" "$(cat "$sim" 2>/dev/null || echo none)" > "$pfile"
  arch=$(rec_prompt "builder" "$m" "away-resume-$run_id" "$pfile")
  log=doc-wip/away-runs/$run_id.$short.log; rc=$log.rc; rm -f "$rc"
  # the prompt goes in as a file: a command line over ~32 KB fails on Windows (Argument list too long)
  { timeout "$cap" opencode run -m "$m" "Your full task prompt is the file $(pwd)/$pfile. Read it completely first, then follow it exactly." 2>&1; echo $? > "$rc"; } | tee "$log"
  if [ "$(cat "$rc" 2>/dev/null)" = 0 ] && [ -s "$log" ]; then
    rec_done "$arch" "builder" "$m" "ok" "$log"; exit 0
  fi
  rec_done "$arch" "builder" "$m" "**FAILED** (quota, tokens, protocol error or no output; log $log); next model" "$log"
  echo "away: $m failed (see $log); trying the next model" >&2
  printf '%s %s failed\n' "$(date -u +%FT%TZ)" "$m" >> doc-wip/away-runs/failed-models.log
done
sleep 120
exit 1
