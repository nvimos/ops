#!/usr/bin/env bash
# Removes the Mac runner's places of branches that are gone on Windows (TASK-255). From Windows:
# make mac-prune (tool/mac.ps1), which pipes this file to `ssh <host> bash -s -- <dir> <slot>...`
# with every local branch as a slot. Removed: ~/<dir>/wt/<slot> (its ops and relay worktrees) and
# the refs mac-run/<slot> in ops.git and the relay clone. main's place (~/<dir>/ops) always stays.
set -euo pipefail

dir=$1
shift
ts=$HOME/$dir
keep=" main $* "

say() { printf '%7s %s\n' "$1" "$2"; }

for wt in "$ts"/wt/*/; do
  [ -d "$wt" ] || continue
  slot=$(basename "$wt")
  case $keep in *" $slot "*) continue ;; esac
  [ -e "$wt/ops/.git" ] && git -C "$ts/ops.git" worktree remove --force "$wt/ops"
  [ -e "$wt/relay/.git" ] && git -C "$ts/relay" worktree remove --force "$wt/relay"
  rm -rf "$wt"
  say removed "wt/$slot"
done
git -C "$ts/ops.git" worktree prune
git -C "$ts/relay" worktree prune

for repo in "$ts/ops.git" "$ts/relay"; do
  git -C "$repo" for-each-ref --format='%(refname)' refs/heads/mac-run | while read -r ref; do
    slot=${ref#refs/heads/mac-run/}
    case $keep in *" $slot "*) continue ;; esac
    git -C "$repo" update-ref -d "$ref"
    say removed "$(basename "$repo") mac-run/$slot"
  done
done
