#!/usr/bin/env bash
# Get what the mod is built with, without the game: the libraries that the game contains and BaseMod, all from their public downloads, and
# stand-ins for the classes of the game that the mod uses and for one that the public BaseMod does not have yet.
# The result can build the mod and open a window, but not play.
# Usage: ./get-libs.sh [DIR, default lib]
set -euo pipefail
cd "$(dirname "$0")"
lib=${1:-lib}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$lib" "$work/game"

fetch() {  # URL SHA256 FILE
  curl -fsSL --retry 3 -o "$work/$3" "$1"
  echo "$2  $work/$3" | shasum -a 256 -c - > /dev/null || { echo "wrong checksum: $1" >&2; exit 1; }
}
central=https://repo1.maven.org/maven2
fetch $central/com/badlogicgames/gdx/gdx/1.9.5/gdx-1.9.5.jar \
  dee9df299c0aa8f7872851433fe383103bf476df4d22461693bdcf3fbdb68c1b gdx.jar
fetch $central/com/badlogicgames/gdx/gdx-platform/1.9.5/gdx-platform-1.9.5-natives-desktop.jar \
  2ea9a3c1b148357e0ef89f578078bcff712f101cc0cce6d41c6f531f1dc2c0af gdx-natives.jar
fetch $central/com/badlogicgames/gdx/gdx-backend-lwjgl/1.9.5/gdx-backend-lwjgl-1.9.5.jar \
  dd759b9822b8ca31acaed08ac1172155d0d1745e30dade3df941196f47d4ebc8 backend.jar
fetch $central/org/lwjgl/lwjgl/lwjgl/2.9.2/lwjgl-2.9.2.jar \
  5be32082256ff3b7aa4a4a740fb9960375d83cfdaa8b79b62c28df1d7f1a3e31 lwjgl.jar
fetch $central/org/lwjgl/lwjgl/lwjgl-platform/2.9.2/lwjgl-platform-2.9.2-natives-osx.jar \
  5e44df30c38ecf9c1d0aa0c343773e04932c58106639019ede01f5d8ea5e961a lwjgl-natives.jar
fetch $central/net/java/dev/jna/jna/4.5.1/jna-4.5.1.jar \
  fbc9de96a0cc193a125b4008dbc348e9ed54e5e13fc67b8ed40e645d303cc51b jna.jar
fetch https://github.com/daviscook477/BaseMod/releases/download/v5.5.0/BaseMod.jar \
  81b6b39322497962dfbab39d938ac119a62a7f14239dd52a0722cefafe08b2e2 BaseMod.jar

for jar in gdx gdx-natives backend lwjgl lwjgl-natives jna; do unzip -qo "$work/$jar.jar" -d "$work/game"; done
find stand-ins -name '*.java' -print0 | xargs -0 javac --release 8 -Xlint:-options -cp "$work/game:$work/BaseMod.jar" -d "$work/game"
jar cf "$lib/desktop-1.0.jar" -C "$work/game" .
cp "$work/BaseMod.jar" "$lib/"
