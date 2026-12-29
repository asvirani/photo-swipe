#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d "$out/swipe.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Photo Swipe.app"
res="$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/MacOS" "$res" "$stage/AppIcon.iconset"
swiftc -swift-version 5 -O Tools/Artwork.swift -o "$stage/Artwork"
"$stage/Artwork" "$res" "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$res/AppIcon.icns"
cp Resources/Swing.* "$res/"
cp Info.plist "$bundle/Contents/"
plutil -lint "$bundle/Contents/Info.plist" PhotoSwipe.entitlements
compile_app() {
  swiftc -swift-version 5 -O -whole-module-optimization -target "$1-apple-macosx14.0" -parse-as-library Sources/*.swift -o "$2"
}
executable="$bundle/Contents/MacOS/PhotoSwipe"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  compile_app arm64 "$stage/arm64"
  compile_app x86_64 "$stage/x86_64"
  xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$executable"
else
  compile_app "$(uname -m)" "$executable"
fi
codesign --force -s - --timestamp=none --options runtime --entitlements PhotoSwipe.entitlements "$bundle"
codesign --verify --strict --deep --verbose=2 "$bundle"
if [[ -e "$out/Photo Swipe.app" ]]; then
  mv "$out/Photo Swipe.app" "$stage/previous.app"
fi
mv "$bundle" "$out/Photo Swipe.app"
echo "$out/Photo Swipe.app"
