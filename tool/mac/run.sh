#!/usr/bin/env bash
# One run on the Mac runner (TASK-255). From Windows: make mac-test / mac-snappy (tool/mac.ps1),
# which pushes the commits first and pipes this file to
#   ssh <host> bash -s -- <what> <dir> <slot> <commit> <relay-commit> <timeout> <concurrency> [files...]
# The slot is the local branch: main runs in ~/<dir>/ops and ~/<dir>/relay, any other branch in
# ~/<dir>/wt/<slot>/ops and .../relay, git worktrees made on its first run. <relay-commit> is `-` when
# there was no relay to push: then the relay's own main from GitHub. The exit code is the run's.
set -euo pipefail

what=$1 dir=$2 slot=$3 commit=$4 relay_commit=$5 timeout=$6 concurrency=$7
shift 7
[ "$concurrency" != 0 ] || concurrency=$(sysctl -n hw.physicalcpu)
ts=$HOME/$dir
export PATH=$HOME/tools/flutter/bin:$HOME/tools/nvim/bin:$PATH

if [ "$slot" = main ]; then
  ops=$ts/ops relay=$ts/relay
else
  ops=$ts/wt/$slot/ops relay=$ts/wt/$slot/relay
fi

# One run per slot at a time; a second waits (a lock older than an hour is a killed run's).
lock=$ts/wt/.lock-$slot
mkdir -p "$ts/wt"
for _ in $(seq 1800); do
  mkdir "$lock" 2>/dev/null && break
  if [ -n "$(find "$lock" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then rm -rf "$lock"; continue; fi
  sleep 2
done
trap 'rm -rf "$lock"' EXIT

if [ ! -e "$ops/.git" ]; then
  git -C "$ts/ops.git" worktree add -q --detach "$ops" "$commit"
fi
git -C "$ops" -c advice.detachedHead=false checkout -q -f --detach "$commit"

if [ "$relay_commit" = - ]; then
  git -C "$ts/relay" fetch -q origin
  relay_commit=$(git -C "$ts/relay" rev-parse origin/main)
fi
if [ ! -e "$relay/.git" ]; then
  git -C "$ts/relay" worktree add -q --detach "$relay" "$relay_commit"
fi
git -C "$relay" -c advice.detachedHead=false checkout -q -f --detach "$relay_commit"
export NVIMOS_BACKEND=$relay

echo "$(git -C "$ops" log -1 --format='%h %s') (relay $(git -C "$relay" log -1 --format=%h))" \
  "on $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m)"

cd "$ops"
if ! out=$(flutter pub get 2>&1); then
  echo "$out"
  exit 1
fi

case $what in
  snappy)
    flutter test --timeout "$timeout" --concurrency="$concurrency" \
      test/snappy_tasks_test.dart test/snappy_files_test.dart
    ;;
  test)
    # No files: the whole suite.
    flutter test --timeout "$timeout" --concurrency="$concurrency" "$@"
    ;;
  *)
    echo "unknown run: $what" >&2
    exit 2
    ;;
esac
