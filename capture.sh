#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
temp="$(cd "${1:-build}" && pwd)"
qa="$temp/Sketch.app"
ditto "$temp/Photo Swipe.app" "$qa"
plutil -replace CFBundleIdentifier -string local.photoswipe.layout "$qa/Contents/Info.plist"
swiftc -D CAPTURE -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -parse-as-library Sources/*.swift Tests/Capture.swift -o "$qa/Contents/MacOS/PhotoSwipe"
codesign -s - -f "$qa"
"$qa/Contents/MacOS/PhotoSwipe" "$temp" "${2:-}"
for name in welcome review portrait compact welcomeSmall video batch pending; do
    if [[ -e "$temp/$name.png" ]]; then
        sips -Z 1024 "$temp/$name.png" --out "$temp/$name-sm.png" >/dev/null
    fi
done
