#!/usr/bin/env bash
# Build the mod, start the real game with it in a throwaway copy, and look at the game's window from outside.
# The game runs without Steam and network, and does not touch your saves.
# The screen must be unlocked. Takes the focus and the mouse for about a minute: do not use the Mac meanwhile.
# Usage: ./verify.sh [GAME.app]     default: the game in the Steam folder
# Environment: MVN (default mvn), JAVA_HOME (JDK 9 or newer), KEEP=1 (keep the folder of the runs)
# Needs the Command Line Tools, and ModTheSpire and BaseMod from the Steam Workshop.
set -euo pipefail
cd "$(dirname "$0")"
repo=$PWD
steam="$HOME/Library/Application Support/Steam/steamapps"
app=${1:-$steam/common/SlayTheSpire/SlayTheSpire.app}
die() { echo "FAILED: $*" >&2; exit 1; }
[ -f "$app/Contents/Resources/desktop-1.0.jar" ] || die "not a Slay the Spire app: $app"
res=$(cd "$app/Contents/Resources" && pwd)
javac=${JAVA_HOME:+$JAVA_HOME/bin/}javac

# (-P: the sandbox compares real paths)
work=$(cd "$(mktemp -d)" && pwd -P)
game=''
cleanup() {
  [ -z "$game" ] || kill -9 "$game" 2> /dev/null || true
  if [ "${KEEP:-}" = 1 ]; then echo "kept: $work"; else rm -rf "$work"; fi
}
trap cleanup EXIT

find_mod() {  # NAME.jar
  local found
  found=$(find "$steam/workshop/content/646570" "$repo/lib" -name "$1" 2> /dev/null | sed -n 1p)
  [ -n "$found" ] || die "$1 is not in the Steam Workshop folder: subscribe to it"
  echo "$found"
}
mts=$(find_mod ModTheSpire.jar)
basemod=$(find_mod BaseMod.jar)

mkdir -p "$work"/{build/lib,classes,natives,config,Other.app/Contents/MacOS}
cp -R pom.xml src "$work/build/"
cp -c "$res/desktop-1.0.jar" "$work/build/lib/"
cp "$basemod" "$work/build/lib/"
"${MVN:-mvn}" -q -f "$work/build/pom.xml" package || die "the build"
mod=$work/build/target/BorderlessFullscreen.jar

watch=$work/Other.app/Contents/MacOS/watch
clang -fobjc-arc -Wall -Werror -framework AppKit -o "$watch" tests/watch.m
plutil -create xml1 "$work/Other.app/Contents/Info.plist"
plutil -insert CFBundleExecutable -string watch "$work/Other.app/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string borderlessfs.verify.other "$work/Other.app/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$work/Other.app/Contents/Info.plist"

# An app of https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon handles its window itself, and may count in pixels
unzip -q "$res/desktop-1.0.jar" liblwjgl.dylib -d "$work/natives"
own=no hidpi=no
if grep -q coverScreenWhileFocused "$work/natives/liblwjgl.dylib"; then
  own=yes
  [ ! -e "$res/hidpi" ] || hidpi=yes
fi
if [ $hidpi = yes ]; then size=$("$watch" size pixels); else size=$("$watch" size); fi
read -r width height <<< "$size"

[ $hidpi = no ] || touch "$work/config/hidpi"
"$javac" --release 8 -Xlint:-options -cp "$mod:$res/desktop-1.0.jar" -d "$work/classes" tests/ConfigCheck.java
(cd "$work/config" && "$res/jre/bin/java" -Djava.io.tmpdir="$work" -cp "$mod:$res/desktop-1.0.jar:$work/classes" \
  borderlessfs.ConfigCheck "$width" "$height") || die "the settings button"
echo "OK: the settings button saves borderless at ${width}x$height"

look() {  # NAME WIDTH HEIGHT BORDERLESS: start the game with these settings, and print what watch sees
  local run=$work/$1 rc=0
  mkdir -p "$run"/{game/mods,game/preferences,home,tmp}
  cp -c "$res/desktop-1.0.jar" "$run/game/"
  cp -Rc "$res/jre" "$run/game/jre"
  cp "$mts" "$run/game/ModTheSpire.jar"
  cp "$basemod" "$mod" "$run/game/mods/"
  [ $hidpi = no ] || touch "$run/game/hidpi"
  printf '%s\n%s\n60\nfalse\n%s\nfalse\n' "$2" "$3" "$4" > "$run/game/info.displayconfig"
  echo '{"DEFAULT_SLOT":"0","PROFILE_NAME":"Verify"}' > "$run/game/preferences/STSSaveSlots"
  echo '{"name":"Verify","alias":"verify"}' > "$run/game/preferences/STSPlayer"
  echo '{"Master Volume":"0.0"}' > "$run/game/preferences/STSSound"
  echo '{"Upload Data":"false"}' > "$run/game/preferences/STSGameplaySettings"
  (cd "$run/game" && exec env HOME="$run/home" sandbox-exec -D HOME_DIR="$HOME" -D RUN_DIR="$run" -f "$repo/tests/no-steam.sb" \
    jre/bin/java -Xmx1G -Duser.home="$run/home" -Djava.io.tmpdir="$run/tmp" \
    -jar ModTheSpire.jar --skip-launcher --skip-intro --mods basemod,borderlessfullscreen) > "$run/game.log" 2>&1 &
  game=$!
  "$watch" "$game" "$work/Other.app" > "$run/seen" 2> "$run/watch.log" || rc=$?
  kill -0 "$game" 2> /dev/null || { echo "the game ended by itself" >> "$run/seen"; rc=1; }
  # (-9: a game that is asked to end can hang, and would keep the focus)
  kill -9 "$game" 2> /dev/null || true
  wait "$game" 2> /dev/null || true
  game=''
  if [ $rc != 0 ]; then
    tail -25 "$run/game.log" >&2
    die "$1: $(cat "$run/seen")"
  fi
}
expect() {  # NAME LEVEL COVERS WIDTH HEIGHT BORDERLESS: compare that, and the settings after the start
  local run=$work/$1 config
  # an app that handles its window itself may keep the pointer as it was
  [ $own = no ] || sed -i '' -E '/^under/s/pointer (hidden|visible)/pointer visible/' "$run/seen"
  diff - "$run/seen" >&2 << END || die "$1: < expected, > seen"
with the focus: level $2, pointer hidden, $3
under another app: level 0, pointer visible, $3
with it again: level $2, pointer hidden, $3
under a palette: level 0, pointer visible, $3
after the palette: level $2, pointer hidden, $3
END
  config=$(tr '\n' ' ' < "$run/game/info.displayconfig")
  [ "$config" = "$4 $5 60 false $6 false " ] || die "$1: the saved settings are $config"
  grep -q '^\[BorderlessFullscreen\] Started\.' "$run/game.log" || die "$1: the mod did not start"
  if grep -E '\[BorderlessFullscreen\].*(Could not|Exception|Error)' "$run/game.log" >&2; then die "$1: the mod reports an error"; fi
  if grep -q 'BorderlessFullscreen\] This app handles its window itself' "$run/game.log"; then left=yes; else left=no; fi
  [ $left = $own ] || die "$1: app handles its window itself: $own, mod leaves it alone: $left"
  echo "OK: $1"
}

look borderless-from-another-display $((width - 408)) $((height - 98)) true
expect borderless-from-another-display 26 "covers the display" "$width" "$height" true
look framed 1280 720 false
expect framed 0 "part of the display" 1280 720 false
if [ $own = yes ]; then
  echo "OK: the mod sets the size, and leaves the window to this app"
else
  echo "OK: the mod works in this app"
fi
