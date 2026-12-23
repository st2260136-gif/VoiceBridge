#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
d=$(mktemp -d "${TMPDIR:-/tmp}/VoiceBridge-build.XXXXXXXX")
app="$d/VoiceBridge.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -swift-version 5 -module-cache-path "$d/cache" Logic.swift Tests.swift -o "$d/tests"
"$d/tests"
for cpu in arm64 x86_64; do
    swiftc -target "${cpu}-apple-macosx14.0" -module-cache-path "$d/cache" -swift-version 5 -O Logic.swift Hardware.swift main.swift -o "$d/$cpu"
done
lipo -create "$d/arm64" "$d/x86_64" -output "$app/Contents/MacOS/VoiceBridge"
codesign --force --sign - --identifier local.voicebridge.todesk "$app"
codesign --verify --strict "$app"
echo "$app"
