#!/usr/bin/env bash
# Build the stand-in for the desktop, a library that keeps the focus and the mouse of a game inside the game. It comes from
# https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon, tests/window/stand_in_desktop.m, and is kept in target/.
# Usage: tests/get-stand-in.sh LIBRARY.dylib
set -euo pipefail
commit=92125ff22ce648ac0d27349ea970b859d9119398
source=$(cd "$(dirname "$0")/.." && pwd)/target/stand-in
if [ "$(git -C "$source" rev-parse HEAD 2> /dev/null)" != $commit ]; then
  rm -rf "$source"
  git clone -q https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon.git "$source"
  git -C "$source" -c advice.detachedHead=false checkout -q $commit
fi
"$source/tests/window/build-desktop.sh" "$1"
