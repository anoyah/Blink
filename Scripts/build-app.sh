#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config="${CONFIGURATION:-Release}"
xcodebuild -project SwiftView.xcodeproj -scheme SwiftView -configuration "$config" -destination 'platform=macOS' -derivedDataPath "$PWD/.build/xcode" build CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}"
app=".build/xcode/Build/Products/$config/Blink.app"
[[ -x "$app/Contents/MacOS/Blink" ]]
plutil -lint "$app/Contents/Info.plist"
codesign --verify --strict "$app"
if [[ "$config" != Release ]]; then
    echo "Built $app"
    exit
fi
mkdir -p dist
rm -rf dist/Blink.app
ditto "$app" dist/Blink.app
plutil -lint dist/Blink.app/Contents/Info.plist
codesign --verify --strict dist/Blink.app
echo 'Built dist/Blink.app'
