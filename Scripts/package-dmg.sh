#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d dist/Blink.app ]] || ./Scripts/build-app.sh
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R dist/Blink.app "$stage/"
cp LICENSE "$stage/LICENSE.txt"
ln -s /Applications "$stage/Applications"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$stage/Blink.app/Contents/Info.plist")
hdiutil create -volname Blink -srcfolder "$stage" -format UDZO -ov "dist/Blink-$version.dmg"
