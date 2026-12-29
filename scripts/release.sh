#!/bin/bash
# Local, ad-hoc signed universal build. No distribution credentials required.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/release"
mkdir -p "$out"
stage=$(mktemp -d "$out/staging.XXXXXX")
trap 'rm -rf "$stage"' EXIT
xcodebuild -project RunningMonitor.xcodeproj -scheme RunningMonitor -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build/Xcode \
  ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" build
app="$stage/RunningMonitor.app"
ditto .build/Xcode/Build/Products/Release/RunningMonitor.app "$app"
codesign --verify --deep --strict "$app"
archs=$(lipo -archs "$app/Contents/MacOS/RunningMonitor")
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || exit 1
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
dmg="$out/RunningMonitor-$version.dmg"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -fs HFS+ -volname "Running Monitor $version" -srcfolder "$stage" "$dmg"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
