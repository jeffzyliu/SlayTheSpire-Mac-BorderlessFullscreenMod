#!/usr/bin/env bash
# Build the stand-in for the desktop, a library that keeps the focus and the mouse of a game inside the game. It comes from
# https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon, tests/window/stand_in_desktop.m, and is kept in target/.
# Usage: tests/get-stand-in.sh LIBRARY.dylib
set -euo pipefail
url=https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon.git
commit=9f9f622e4110c05789b3a822f2f82923025f85c3
source=$(cd "$(dirname "$0")/.." && pwd)/target/stand-in
[ -d "$source/.git" ] || git clone -q "$url" "$source"
if [ "$(git -C "$source" rev-parse HEAD)" != $commit ]; then
  git -C "$source" cat-file -e "$commit^{commit}" 2> /dev/null || git -C "$source" fetch -q "$url" $commit
  git -C "$source" -c advice.detachedHead=false checkout -q $commit
fi
"$source/tests/window/build-desktop.sh" "$1"
