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
# For Apple Silicon and Intel, macOS 11 or newer. The compatibility libraries are for Swift
# concurrency, which Snowfall does not use, and newer command line tools lack them for Intel.
compile() { swiftc -O -runtime-compatibility-version none -target "$1-apple-macos11" *.swift -o "$tmp/$1"; }
compile arm64 & arm=$!
compile x86_64
wait $arm
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/Contents/MacOS/Snowfall"
codesign --force --sign - "$app"
"$app/Contents/MacOS/Snowfall" --test "$@"
rm -rf Snowfall.app
ditto "$app" Snowfall.app
