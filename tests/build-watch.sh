#!/usr/bin/env bash
# Build watch.m as an app, so that it can also take the focus as another app does.
# Usage: tests/build-watch.sh OTHER.app
set -euo pipefail
mkdir -p "$1/Contents/MacOS"
clang -fobjc-arc -Wall -Werror -framework AppKit -o "$1/Contents/MacOS/watch" "$(dirname "$0")/watch.m"
plist=$1/Contents/Info.plist
plutil -create xml1 "$plist"
plutil -insert CFBundleExecutable -string watch "$plist"
plutil -insert CFBundleIdentifier -string borderlessfs.verify.other "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
