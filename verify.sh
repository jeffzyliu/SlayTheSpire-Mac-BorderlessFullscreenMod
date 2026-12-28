#!/usr/bin/env bash
# Build the mod, start the real game with it in a throwaway copy, and look at the game's window.
# The game runs without Steam and network, and does not touch your saves.
# Usage: ./verify.sh [--real] [GAME.app]     default: the game in the Steam folder
# The game runs on a stand-in for the desktop, which keeps the focus and the mouse to itself, so you can go on working. That cannot show
# what macOS does by itself. With --real the game gets the real desktop: the screen must be unlocked, and it takes the focus and the mouse
# for about a minute. Do not use the Mac meanwhile. A change of the main display is then not tested.
# Exit status: 0 the mod works, 1 it does not, 2 the stock game crashed at its start, probably by itself: not a pass (see the message).
# Environment: MVN (default mvn), JAVA_HOME (JDK 9 or newer), KEEP=1 (keep the folder of the runs)
# Needs the Command Line Tools, and ModTheSpire and BaseMod from the Steam Workshop.
set -euo pipefail
cd "$(dirname "$0")"
repo=$PWD
steam="$HOME/Library/Application Support/Steam/steamapps"
real=no
if [ "${1:-}" = --real ]; then real=yes; shift; fi
app=${1:-$steam/common/SlayTheSpire/SlayTheSpire.app}
die() { echo "FAILED: $*" >&2; exit 1; }
[ -f "$app/Contents/Resources/desktop-1.0.jar" ] || die "not a Slay the Spire app: $app"
res=$(cd "$app/Contents/Resources" && pwd)
javac=${JAVA_HOME:+$JAVA_HOME/bin/}javac

# (-P: the sandbox compares real paths)
work=$(cd "$(mktemp -d)" && pwd -P)
game=''
cleanup() {
  [ -z "$game" ] || { kill -9 "$game"; wait "$game"; } 2> /dev/null || true
  if [ "${KEEP:-}" = 1 ]; then echo "kept: $work"; else rm -rf "$work"; fi
}
trap cleanup EXIT

workshop=$steam/workshop/content/646570
find_mod() {  # NAME.jar ITEM: the official item in the Workshop; a fork only without it
  local found=$workshop/$2/$1
  [ -f "$found" ] || found=$(find "$workshop" -name "$1" 2> /dev/null | sed -n 1p)
  [ -n "$found" ] || die "$1 is not in the Steam Workshop folder: subscribe to it"
  echo "$found"
}
mts=$(find_mod ModTheSpire.jar 1605060445)
basemod=$(find_mod BaseMod.jar 1605833019)
echo "with ModTheSpire from the Workshop item $(basename "$(dirname "$mts")")"

mkdir -p "$work"/{build/lib,classes,natives,config}
cp -R pom.xml src "$work/build/"
cp -c "$res/desktop-1.0.jar" "$work/build/lib/"
cp "$basemod" "$work/build/lib/"
"${MVN:-mvn}" -q -f "$work/build/pom.xml" package || die "the build"
mod=$work/build/target/BorderlessFullscreen.jar

tests/build-watch.sh "$work/Other.app" || die "tests/watch.m"
watch=$work/Other.app/Contents/MacOS/watch

desktop=() # what puts the game on the stand-in for the desktop
if [ $real = no ]; then
  tests/get-stand-in.sh "$work/desktop.dylib" || die "the stand-in for the desktop"
  desktop=(env "DYLD_INSERT_LIBRARIES=$work/desktop.dylib")
fi

# An app of https://github.com/jeffzyliu/SlayTheSpire-AppleSilicon handles its window itself, and may count in pixels. The processor tells
# which app it is, not the method that the mod looks for: so a method that is gone is noticed.
unzip -q "$res/desktop-1.0.jar" liblwjgl.dylib -d "$work/natives"
own=no hidpi=no
misplaced=true # the window opens there as with several displays, and the mod has to move it
if [ "$(lipo -archs "$work/natives/liblwjgl.dylib")" = arm64 ]; then
  own=yes
  misplaced=false
  [ ! -e "$res/hidpi" ] || hidpi=yes
fi
if [ $hidpi = yes ]; then size=$("$watch" size pixels); else size=$("$watch" size); fi
read -r width height <<< "$size"
read -r points_wide points_high <<< "$("$watch" size)"

[ $hidpi = no ] || touch "$work/config/hidpi"
"$javac" --release 8 -Xlint:-options -cp "$mod:$res/desktop-1.0.jar" -d "$work/classes" tests/ConfigCheck.java
(cd "$work/config" && ${desktop[@]+"${desktop[@]}"} "$res/jre/bin/java" ${desktop[@]+-Dapple.awt.UIElement=true} -Djava.io.tmpdir="$work" -cp "$mod:$res/desktop-1.0.jar:$work/classes" \
  borderlessfs.ConfigCheck "$width" "$height") || die "info.displayconfig"
echo "OK: the mod saves borderless at ${width}x$height"

mkdir -p "$work/check"
"$javac" --release 8 -Xlint:-options -cp "$work/build/target/classes:$basemod:$res/desktop-1.0.jar" -d "$work/check" tests/DisplayCheck.java
echo '{"modid":"displaycheck","name":"DisplayCheck","version":"1.0.0","author_list":[],"description":""}' > "$work/check/ModTheSpire.json"
(cd "$work/check" && zip -qr "$work/DisplayCheck.jar" .)

near() { awk -v a="$1" -v b="$2" -v c="$3" -v d="$4" -v by="$5" 'BEGIN {exit !((a - c)^2 <= by^2 && (b - d)^2 <= by^2)}'; }
tell() {  # COMMAND: for DisplayCheck.java, which deletes it when it is done and state shows the result
  local file=$run/game/command
  echo "$1" > "$file.new"
  mv "$file.new" "$file"
  for _ in {1..50}; do [ -e "$file" ] || return 0; sleep 0.1; done
  tail -25 "$run/game.log" >&2
  die "the game does not obey: $1"
}
state() { sed -n "s/^$1: //p" "$run/game/state"; }  # KEY
wait_for_display() {  # until DisplayCheck.java has made its changes, however slow the Mac is
  for _ in {1..600}; do
    kill -0 "$game" 2> /dev/null || die "the game crashes when the display changes"
    [ "$(state display)" = changing ] || return 0
    sleep 0.2
  done
  die "after two minutes the test has not yet made its changes of the display"
}
fitted() {  # WIDTH HEIGHT: the main display gets this size in points; the picture must fit into it, and the mouse to the picture
  local window wanted="0 $((points_high - $2)) $1 $2" picture x y left top scale at
  tell "display $1 $2"
  wait_for_display
  for _ in {1..50}; do
    window=$("$watch" window "$game")
    [ "$window" != "$wanted" ] || break
    sleep 0.2
  done
  [ "$window" = "$wanted" ] || die "the window for a display of $1 x $2 is at $window"
  sleep 0.5
  picture=$(state picture)
  [ "$picture" = "${width}x$height drawn in ${width}x$height, last pixel drawn" ] || die "on a display of $1 x $2 the game sees $picture"

  read -r scale left top <<< "$(awk -v w="$width" -v h="$height" -v sw="$1" -v sh="$2" \
    'BEGIN {s = w / sw; if (h / sh > s) s = h / sh; print s, (sw - w / s) / 2, (sh - h / s) / 2}')"
  local px=$((width / 4)) py=$((height / 4))
  read -r x y <<< "$(awk -v s="$scale" -v l="$left" -v t="$top" -v x=$px -v y=$py 'BEGIN {print l + x / s, t + y / s}')"
  # (the pointer of a controller goes to a real main display, whose top is the top of the window)
  tell "pointer $px $py"
  sleep 1
  read -r -a at <<< "$(state pointer)"
  near "${at[0]}" "${at[1]}" "$x" "$y" 2 || die "on a display of $1 x $2 the game moves the pointer to ${at[*]} instead of $x $y"

  tell "mouse $x $(awk -v y="$y" -v o=$((points_high - $2)) 'BEGIN {print y + o}')"
  sleep 1
  read -r -a at <<< "$(state mouse)"
  near "${at[0]}" "${at[1]}" $px $py $((width / $1 + 3)) || die "on a display of $1 x $2 the game sees the mouse at ${at[*]} instead of $px $py"
}
follow_display() {
  tell "stress $points_wide $points_high"
  wait_for_display
  fitted $((points_wide - 408)) $((points_high - 98)) # bars above and below
  fitted $((points_wide - 408)) $((points_high - 500)) # bars left and right
  fitted "$points_wide" "$points_high"
  local window
  window=$(state window)
  [ "$window" = "stays in Mission Control, black background" ] || die "the window: $window"
}

saved() {  # SETTINGS WHEN
  local config
  config=$(tr '\n' ' ' < "$run/game/info.displayconfig")
  [ "$config" = "$1 " ] || die "$(basename "$run"): the saved settings $2 are $config"
}
press_settings_button() {  # in a window with a frame; what it saves must last until the next start
  local switches
  saved "1280 720 60 false false false" "before the button"
  tell button
  saved "$width $height 60 false true false" "after the button on the settings page"
  switches=$(state switches)
  # (the game offers one resolution for borderless, and many for a window)
  [ "$switches" = "fullscreen false, borderless true, resolutions 1" ] || die "after the button, the game's own options show: $switches"
  tell vsync
  saved "$width $height 60 false true true" "after the button and a change of VSync"

  tell "resolution 1280 720"
  tell vsync
  saved "1280 720 60 false true false" "after another resolution"
  tell button
  saved "$width $height 60 false true false" "after the button in borderless mode"
  tell vsync
  saved "$width $height 60 false true true" "after the button in borderless mode and a change of VSync"
}

report() {  # WHEN: print what is seen of the window on the stand-in, in the words of watch
  local window part="part of the display"
  sleep 1
  window=$("$watch" window "$game") || { echo "$1: $window"; return 1; }
  [ "$window" != "0 0 $points_wide $points_high" ] || part="covers the display"
  echo "$1: $(state focus), $part"
}
change_focus() {  # the same steps as watch
  for _ in {1..900}; do
    ! grep -qs '^switches: ' "$run/game/state" || break
    kill -0 "$game" 2> /dev/null || break
    sleep 0.1
  done
  grep -qs '^switches: ' "$run/game/state" || { echo "the game did not reach its main menu"; return 1; }
  local x y wide high
  read -r x y wide high <<< "$("$watch" window "$game")"
  [ -n "$high" ] || { echo "the game opened no window"; return 1; }
  tell "mouse $((x + wide / 4)) $((y + high * 3 / 4))"
  report "with the focus"
  tell "other-app 1"
  report "under another app"
  tell "other-app 0"
  report "with it again"
  tell "palette 1"
  report "under a palette"
  tell "palette 0"
  report "after the palette"
  tell "mouse -50 -50"
  report "with the mouse on another display"
}

check_who_handles_window() {
  local left=no
  if grep -q 'BorderlessFullscreen\] This app handles its window itself' "$run/game.log"; then left=yes; fi
  [ $left = $own ] || die "the app and the mod disagree about who handles the window. The app does it itself: $own; the mod leaves it to the app: $left. They agree through the name of the method coverScreenWhileFocused: see GameWindow.java, and the LWJGL patches of the app"
}
stock_game_crashed() {  # probably by itself, while it opened its window
  local log
  [ $own = no ] && [ ! -e "$run/game/state" ] || return 1
  log=$(find "$run/game" -name 'hs_err_pid*.log' | sed -n 1p)
  [ -n "$log" ] || return 1
  # The mod calls macOS through JNA, so a crash in such a call has that in the stack. But the mod can also make another thread crash.
  [[ ! $(sed -n '/^Stack:/,/P R O C E S S/p' "$log") =~ jna|borderlessfs ]]
}

look() {  # NAME WIDTH HEIGHT BORDERLESS: start the game with these settings, and write what is seen of its window
  local rc=0
  run=$work/$1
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
    ${desktop[@]+"${desktop[@]}"} jre/bin/java ${desktop[@]+-Dapple.awt.UIElement=true "-DstandInDesktop=$work/desktop.dylib"} "-DopenInWrongPlace=$misplaced" -Xmx1G -Duser.home="$run/home" -Djava.io.tmpdir="$run/tmp" \
    -jar ModTheSpire.jar --skip-launcher --skip-intro --mods basemod,borderlessfullscreen,displaycheck) > "$run/game.log" 2>&1 &
  game=$!
  if [ $real = yes ]; then "$watch" "$game" "$work/Other.app" 2> "$run/watch.log"; else change_focus; fi > "$run/seen" || rc=$?
  if [ $rc = 0 ]; then
    check_who_handles_window
    if [ "$4" = false ]; then press_settings_button
    elif [ $real = no ]; then follow_display
    else echo "not tested: a change of the main display, which needs the stand-in for the desktop"; fi
  fi
  kill -0 "$game" 2> /dev/null || { echo "the game ended by itself" >> "$run/seen"; rc=1; }
  # (-9: a game that is asked to end can hang, and would keep the focus)
  kill -9 "$game" 2> /dev/null || true
  wait "$game" 2> /dev/null || true
  game=''
  if stock_game_crashed; then
    echo "NOT TESTED: the stock game crashed before its first frame. Probably this is the known fault of the stock LWJGL, which touches the window on the wrong thread: it ends about one start in ten, also without the mod. Run it again. If it comes twice in a row, look for the cause in the mod." >&2
    exit 2
  fi
  if [ $rc != 0 ]; then
    tail -25 "$run/game.log" >&2
    die "$1: $(cat "$run/seen")"
  fi
}
expect() {  # NAME LEVEL COVERS SETTINGS: compare that, and the settings at the end
  local run=$work/$1
  # an app that handles its window itself may keep the pointer as it was
  [ $own = no ] || sed -i '' -E '/^(under|with the mouse)/s/pointer (hidden|visible)/pointer visible/' "$run/seen"
  # (the last line only on the stand-in: watch does not do that)
  diff - "$run/seen" >&2 << END || die "$1: < expected, > seen"
with the focus: level $2, pointer hidden, $3
under another app: level 0, pointer visible, $3
with it again: level $2, pointer hidden, $3
under a palette: level 0, pointer visible, $3
after the palette: level $2, pointer hidden, $3$([ $real = yes ] || printf '\n%s' "with the mouse on another display: level $2, pointer visible, $3")
END
  saved "$4" "at the end"
  grep -q '^\[BorderlessFullscreen\] Started\.' "$run/game.log" || die "$1: the mod did not start"
  if grep -E '\[BorderlessFullscreen\].*(Could not|Exception|Error)' "$run/game.log" >&2; then die "$1: the mod reports an error"; fi
  echo "OK: $1"
}

look borderless-from-another-display $((width - 408)) $((height - 98)) true
expect borderless-from-another-display 26 "covers the display" "$width $height 60 false true false"
look framed 1280 720 false
expect framed 0 "part of the display" "$width $height 60 false true true"
if [ $own = yes ]; then
  echo "OK: the mod fits the game to the display, and leaves the rest to this app"
else
  echo "OK: the mod works in this app"
fi
