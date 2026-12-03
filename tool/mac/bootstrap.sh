#!/usr/bin/env bash
# Sets up the Mac runner from nothing (TASK-255, OpenSpec change ops-mac-runner); run again, it does
# nothing. Needs only git, curl and Xcode on the Mac. From Windows: make mac-bootstrap, which pipes
# this file to `ssh <host> bash -s -- <dir>`.
#   ~/tools/flutter   Flutter at the Windows machine's version
#   ~/tools/nvim      Neovim's macOS arm64 release
#   ~/<dir>/ops.git   bare clone of GitHub over HTTPS (origin), the Windows remote pushes here
#   ~/<dir>/ops       its worktree, detached at the commit under test
#   ~/<dir>/relay     the relay, beside the worktree (the tests look for ../relay)
set -euo pipefail

dir=${1:-ts}
flutter_version=${FLUTTER_VERSION:-3.50.0}
tools=$HOME/tools
ts=$HOME/$dir
export PATH=$tools/flutter/bin:$tools/nvim/bin:$PATH

say() { printf '%9s %s\n' "$1" "$2"; }

mkdir -p "$tools" "$ts"

if [ ! -x "$tools/flutter/bin/flutter" ]; then
  git clone -q -c advice.detachedHead=false --depth 1 -b "$flutter_version" \
    https://github.com/flutter/flutter.git "$tools/flutter"
  say cloned "flutter $flutter_version"
elif [ "$(git -C "$tools/flutter" describe --tags --exact-match 2>/dev/null)" != "$flutter_version" ]; then
  git -C "$tools/flutter" fetch -q --depth 1 origin tag "$flutter_version"
  git -C "$tools/flutter" -c advice.detachedHead=false checkout -q "$flutter_version"
  say updated "flutter $flutter_version"
fi

marker=$tools/flutter/bin/cache/ops-precache-$flutter_version
if [ ! -e "$marker" ]; then
  flutter config --no-analytics >/dev/null 2>&1 || true
  flutter config --no-cli-animations >/dev/null 2>&1 || true
  flutter precache --macos >/dev/null
  touch "$marker"
  say cached "flutter macos artifacts"
fi

if [ ! -x "$tools/nvim/bin/nvim" ]; then
  rm -rf "$tools/nvim-macos-arm64"
  curl -fsSL https://github.com/neovim/neovim/releases/download/stable/nvim-macos-arm64.tar.gz \
    | tar xz -C "$tools"
  mv "$tools/nvim-macos-arm64" "$tools/nvim"
  say installed "$(nvim --version | head -1)"
fi

if [ ! -d "$ts/ops.git" ]; then
  git clone -q --bare https://github.com/nvimos/ops.git "$ts/ops.git"
  git -C "$ts/ops.git" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
  git -C "$ts/ops.git" fetch -q origin
  say cloned "$ts/ops.git"
fi

if [ ! -e "$ts/ops/.git" ]; then
  git -C "$ts/ops.git" worktree add -q --detach "$ts/ops" origin/main
  say added "worktree $ts/ops"
fi

if [ ! -d "$ts/relay/.git" ]; then
  git clone -q https://github.com/nvimos/relay.git "$ts/relay"
  say cloned "$ts/relay"
fi
