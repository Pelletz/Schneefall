#!/bin/sh
# Builds Snowfall.app and runs the self-test.
set -e
cd "$(dirname "$0")"
# macOS tags files in Documents with attributes codesign rejects, so build somewhere else.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Snowfall.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -O main.swift Snow.swift SnowmanLayer.swift -o "$app/Contents/MacOS/Snowfall"
codesign --force --sign - "$app"
"$app/Contents/MacOS/Snowfall" --test "$@"
rm -rf Snowfall.app
ditto "$app" Snowfall.app
