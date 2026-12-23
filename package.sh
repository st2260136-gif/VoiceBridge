#!/bin/zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:A:h}"
version=$(plutil -extract CFBundleShortVersionString raw Source/Info.plist)
d=$(mktemp -d "${TMPDIR:-/tmp}/VoiceBridge-package.XXXXXXXX")
name="VoiceBridge-$version"
mkdir -p "$d/$name/Source"
/bin/zsh Source/build.sh | tee "$d/build.log"
app=$(tail -n 1 "$d/build.log")
ditto "$app" "$d/$name/VoiceBridge.app"
cp Source/{Info.plist,Logic.swift,Tests.swift,Hardware.swift,main.swift,build.sh} "$d/$name/Source/"
cp LICENSE AI-Prompt.txt install.command "$d/$name/"
cp INSTALL.md "$d/$name/README.md"
cd "$d/$name"
find . -type f ! -name SHA256SUMS | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done > SHA256SUMS
/bin/zsh install.command --check
cd "$d"
COPYFILE_DISABLE=1 zip -q -X -r "$name.zip" "$name"
unzip -tq "$name.zip"
shasum -a 256 "$d/$name.zip"
