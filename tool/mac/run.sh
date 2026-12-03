#!/usr/bin/env bash
# One run on the Mac runner (TASK-255): checks out <commit> in ~/<dir>/ops, brings the relay up to
# date, then runs <what>. The exit code is the run's. From Windows: make mac-snappy, which pushes the
# commit to the Mac first and pipes this file to `ssh <host> bash -s -- <commit> <what> <dir>`.
set -euo pipefail

commit=$1
what=$2
dir=${3:-ts}
ts=$HOME/$dir
export PATH=$HOME/tools/flutter/bin:$HOME/tools/nvim/bin:$PATH

cd "$ts/ops"
git -c advice.detachedHead=false checkout -q -f --detach "$commit"
git -C "$ts/relay" pull -q --ff-only
echo "$(git log -1 --format='%h %s') on $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m)"

if ! out=$(flutter pub get 2>&1); then
  echo "$out"
  exit 1
fi

case $what in
  snappy)
    # Same per-test timeout and concurrency as make test on Windows (Makefile, dart_test.yaml).
    flutter test --timeout 55s --concurrency=2 test/snappy_tasks_test.dart test/snappy_files_test.dart
    ;;
  *)
    echo "unknown run: $what" >&2
    exit 2
    ;;
esac
