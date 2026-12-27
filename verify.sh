#!/usr/bin/env bash
# Build the mod, start the real game with it in a throwaway copy, and look at the game's window from outside.
# The game runs without Steam and network, and does not touch your saves.
# The screen must be unlocked. Takes the focus and the mouse for about a minute and a half: do not use the Mac meanwhile.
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
read -r points_wide points_high <<< "$("$watch" size)"

[ $hidpi = no ] || touch "$work/config/hidpi"
"$javac" --release 8 -Xlint:-options -cp "$mod:$res/desktop-1.0.jar" -d "$work/classes" tests/ConfigCheck.java
(cd "$work/config" && "$res/jre/bin/java" -Djava.io.tmpdir="$work" -cp "$mod:$res/desktop-1.0.jar:$work/classes" \
  borderlessfs.ConfigCheck "$width" "$height") || die "the settings button"
echo "OK: the settings button saves borderless at ${width}x$height"

mkdir -p "$work/check"
"$javac" --release 8 -Xlint:-options -cp "$mod:$work/build/target/classes:$res/desktop-1.0.jar" -d "$work/check" tests/DisplayCheck.java
echo '{"modid":"displaycheck","name":"DisplayCheck","version":"1.0.0","author_list":[],"description":""}' > "$work/check/ModTheSpire.json"
(cd "$work/check" && zip -qr "$work/DisplayCheck.jar" .)

near() { awk -v a="$1" -v b="$2" -v c="$3" -v d="$4" -v by="$5" 'BEGIN {exit !((a - c)^2 <= by^2 && (b - d)^2 <= by^2)}'; }
fitted() {  # WIDTH HEIGHT: the main display seems to get this size in points; the picture must fit into it, and the mouse to the picture
  local folder=$work/borderless-from-another-display/game window state x y left top scale at
  echo "fit $1 $2" > "$folder/command"
  sleep 3
  window=$("$watch" window "$game")
  [ "$window" = "0 $((points_high - $2)) $1 $2" ] || die "the window for a display of $1 x $2 is at $window"
  state=$(head -1 "$folder/state")
  [ "$state" = "${width}x$height drawn in ${width}x$height, last pixel drawn" ] || die "on a display of $1 x $2 the game sees $state"

  read -r scale left top <<< "$(awk -v w="$width" -v h="$height" -v sw="$1" -v sh="$2" \
    'BEGIN {s = w / sw; if (h / sh > s) s = h / sh; print s, (sw - w / s) / 2, (sh - h / s) / 2}')"
  local px=$((width / 4)) py=$((height / 4))
  read -r x y <<< "$(awk -v s="$scale" -v l="$left" -v t="$top" -v x=$px -v y=$py 'BEGIN {print l + x / s, t + y / s}')"
  # (the pointer of a controller goes to a real main display, whose top is the top of the window)
  echo "pointer $px $py" > "$folder/command"
  sleep 1
  read -r -a at <<< "$("$watch" pointer)"
  near "${at[0]}" "${at[1]}" "$x" "$y" 2 || die "on a display of $1 x $2 the game moves the pointer to ${at[*]} instead of $x $y"

  if [ "$("$watch" pointer "$x" "$(awk -v y="$y" -v o=$((points_high - $2)) 'BEGIN {print y + o}')")" = "not allowed" ]; then
    echo "not tested: the mouse, because macOS does not allow this program to move it"
    return
  fi
  sleep 1
  read -r -a at <<< "$(tail -1 "$folder/state")"
  near "${at[0]}" "${at[1]}" $px $py $((width / $1 + 3)) || die "on a display of $1 x $2 the game sees the mouse at ${at[*]} instead of $px $py"
}
follow_display() {
  echo "stress $points_wide $points_high" > "$work/borderless-from-another-display/game/command"
  sleep 17
  kill -0 "$game" 2> /dev/null || die "the game crashes when the display changes often"
  fitted $((points_wide - 408)) $((points_high - 98)) # bars above and below
  fitted $((points_wide - 408)) $((points_high - 500)) # bars left and right
  fitted "$points_wide" "$points_high"
}

look() {  # NAME WIDTH HEIGHT BORDERLESS: start the game with these settings, and print what watch sees
  local run=$work/$1 rc=0
  mkdir -p "$run"/{game/mods,game/preferences,home,tmp}
  cp -c "$res/desktop-1.0.jar" "$run/game/"
  cp -Rc "$res/jre" "$run/game/jre"
  cp "$mts" "$run/game/ModTheSpire.jar"
  cp "$basemod" "$mod" "$work/DisplayCheck.jar" "$run/game/mods/"
  [ $hidpi = no ] || touch "$run/game/hidpi"
  printf '%s\n%s\n60\nfalse\n%s\nfalse\n' "$2" "$3" "$4" > "$run/game/info.displayconfig"
  echo '{"DEFAULT_SLOT":"0","PROFILE_NAME":"Verify"}' > "$run/game/preferences/STSSaveSlots"
  echo '{"name":"Verify","alias":"verify"}' > "$run/game/preferences/STSPlayer"
  echo '{"Master Volume":"0.0"}' > "$run/game/preferences/STSSound"
  echo '{"Upload Data":"false"}' > "$run/game/preferences/STSGameplaySettings"
  (cd "$run/game" && exec env HOME="$run/home" sandbox-exec -D HOME_DIR="$HOME" -D RUN_DIR="$run" -f "$repo/tests/no-steam.sb" \
    jre/bin/java -Xmx1G -Duser.home="$run/home" -Djava.io.tmpdir="$run/tmp" \
    -jar ModTheSpire.jar --skip-launcher --skip-intro --mods basemod,borderlessfullscreen,displaycheck) > "$run/game.log" 2>&1 &
  game=$!
  "$watch" "$game" "$work/Other.app" > "$run/seen" 2> "$run/watch.log" || rc=$?
  [ $rc != 0 ] || [ "$4" = false ] || follow_display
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
  # and in a window with a frame its pointer is known to be wrong at times
  [ "$own $2" != "yes 0" ] || sed -i '' -E '/^(with|after)/s/pointer (hidden|visible)/pointer hidden/' "$run/seen"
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
  echo "OK: the mod fits the game to the display, and leaves the rest to this app"
else
  echo "OK: the mod works in this app"
fi
