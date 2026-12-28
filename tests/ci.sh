#!/usr/bin/env bash
# The checks that need no game. GitHub runs them (.github/workflows/checks.yml).
# Needs maven, a JDK (9 or newer), shellcheck, the Command Line Tools, and in JAVA_X64 an x86_64 Java 8, for the public LWJGL.
# With WINDOW=1 it also opens a window and takes the focus for half a minute.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(cd "$(mktemp -d)" && pwd -P)
window=''
trap '[ -z "$window" ] || kill -9 "$window" 2> /dev/null; rm -rf "$work"' EXIT
die() { echo "FAILED: $*" >&2; exit 1; }

shellcheck ./*.sh tests/*.sh
version=$(sed -n 's/.*"version": "\(.*\)".*/\1/p' src/main/resources/ModTheSpire.json)
grep -q "^    <version>$version</version>" pom.xml || die "ModTheSpire.json has version $version, pom.xml another one"

tests/build-watch.sh "$work/Other.app"
watch=$work/Other.app/Contents/MacOS/watch
./get-libs.sh "$work/lib"
cp -R pom.xml src "$work/"
mvn -B -q -f "$work/pom.xml" package
echo "OK: the mod builds"

classes=$work/target/classes:$work/lib/desktop-1.0.jar
mkdir "$work"/{tests,config}
javac --release 8 -Xlint:-options -cp "$classes" -d "$work/tests" tests/*.java
java=("$JAVA_X64/bin/java" -Djava.io.tmpdir="$work" -Dorg.lwjgl.opengl.Display.allowSoftwareOpenGL=true -cp "$classes:$work/tests")
read -r width height <<< "$("$watch" size)"
(cd "$work/config" && "${java[@]}" borderlessfs.ConfigCheck "$width" "$height") || die "the settings button"
echo "OK: the settings button saves borderless at ${width}x$height"

[ "${WINDOW:-}" = 1 ] || { echo "not tested: the window (set WINDOW=1)"; exit 0; }
"${java[@]}" borderlessfs.WindowCheck > "$work/window.log" 2>&1 &
window=$!
"$watch" "$window" "$work/Other.app" > "$work/seen" || { cat "$work/window.log" "$work/seen" >&2; die "the window"; }
diff - "$work/seen" << END || { cat "$work/window.log" >&2; die "the window: < expected, > seen"; }
with the focus: level 26, pointer hidden, covers the display
under another app: level 0, pointer visible, covers the display
with it again: level 26, pointer hidden, covers the display
under a palette: level 0, pointer visible, covers the display
after the palette: level 26, pointer hidden, covers the display
END
echo "OK: the window covers the menu bar and hides the pointer only while it has the focus"
