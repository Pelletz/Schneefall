#!/bin/sh
# Builds Snowfall-<version>.dmg.
set -e
cd "$(dirname "$0")"
./build.sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto --noextattr Snowfall.app "$stage/Snowfall.app"
codesign --verify --strict "$stage/Snowfall.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname Snowfall -srcfolder "$stage" -ov -format UDZO "Snowfall-$version.dmg"
