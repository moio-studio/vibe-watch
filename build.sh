#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
target="$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET"

mkdir -p .build
swiftc -target "$target" -O -whole-module-optimization -parse-as-library -module-name WatchCore -emit-module \
    -emit-module-path .build/WatchCore.swiftmodule -emit-library -static \
    Sources/Core/*.swift -o .build/libWatchCore.a
if [[ "${1:-}" == --core-only ]]; then exit 0; fi

app=".build/Vibe Watch.app"
out="$app/Contents"
exe="$out/MacOS/VibeWatch"
mkdir -p "$out/MacOS" "$out/Resources/Licenses"
cp -X Resources/Info.plist "$out/"
cp -X Resources/AppIcon.icns "$out/Resources/"
for region in en ja zh-Hans; do
    mkdir -p "$out/Resources/$region.lproj"
    cp -X "Resources/$region.lproj/InfoPlist.strings" "$out/Resources/$region.lproj/"
done
cp -X Licenses/*.txt "$out/Resources/Licenses/"
cp -X NOTICE.md "$out/Resources/"

sign_identity="${CODESIGN_IDENTITY:--}"
swiftc -target "$target" -O -whole-module-optimization -parse-as-library -default-isolation MainActor \
    -I .build -L .build -lWatchCore \
    Sources/App/*.swift \
    -framework AppKit -framework SwiftUI -framework CoreBluetooth \
    -framework ApplicationServices -framework Carbon -framework CoreGraphics \
    -framework Foundation -framework Combine -framework ServiceManagement \
    -o "$exe"

# Sign inside a clean temporary directory so extended attributes never break verification.
stage=$(mktemp -d "${TMPDIR:-/tmp}/VibeWatch.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
staged="$stage/Vibe Watch.app"
ditto --norsrc --noextattr "$app" "$staged"
codesign --force --sign "$sign_identity" --timestamp=none "$staged"
codesign --verify --strict --deep "$staged"
ditto --norsrc --noextattr "$staged" "$app"
codesign --verify --deep "$app"
printf 'Built %s (signed with %s)\n' "$app" "$sign_identity"
