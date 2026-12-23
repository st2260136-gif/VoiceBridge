#!/bin/zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:A:h}"
fail() { print -u2 -- "$1"; exit 1; }
[[ $(uname -s) = Darwin && $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || fail 'VoiceBridge requires macOS 14 or later.'
[[ $(uname -m) = arm64 || $(uname -m) = x86_64 ]] || fail 'Unsupported processor architecture.'
[[ $EUID -ne 0 ]] || fail 'Use a standard account and run without sudo.'
shasum -a 256 -c SHA256SUMS
verify_app() {
    local bundle="$1"
    codesign --verify --strict --all-architectures "$bundle"
    [[ $(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist") = local.voicebridge.todesk ]] || fail 'Unexpected bundle identifier.'
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist") = 1.3.1 ]] || fail 'Unexpected application version.'
    executable="$bundle/Contents/MacOS/VoiceBridge"
    [[ -x "$executable" ]] || fail 'The executable bit is missing. Extract the original ZIP again on macOS.'
}
verify_app VoiceBridge.app
case "${1:-install}" in
    --check) print 'Package verified. No app was installed or launched.'; exit 0 ;;
    install) root="$HOME/Applications" ;;
    *) fail 'Use --check or install.' ;;
esac
dest="$root/VoiceBridge.app"
for p in "$dest" /Applications/VoiceBridge.app; do
    [[ ! -e "$p" && ! -L "$p" ]] || fail "An app already exists at $p. Check its version before upgrading. No files were replaced."
done
if pgrep -x -u "$UID" VoiceBridge >/dev/null 2>&1; then
    fail 'VoiceBridge is already running. Check the installed version first.'
elif [[ $? -ne 1 ]]; then
    print -u2 'Could not check running processes. Before opening the app, make sure no other copy is running.'
fi
mkdir -p "$root"
stage=$(mktemp -d "$root/.VoiceBridge-Install.XXXXXXXX")
ditto VoiceBridge.app "$stage/VoiceBridge.app"
verify_app "$stage/VoiceBridge.app"
mv -n "$stage/VoiceBridge.app" "$root/"
[[ ! -e "$stage/VoiceBridge.app" ]] || fail "The destination already exists. No files were replaced. Staging folder: $stage"
rmdir "$stage"
verify_app "$dest"
print "Installation complete. Open $dest in Finder to launch the app."
print 'On first launch, VoiceBridge tries to register as a login item. Grant Accessibility and Input Monitoring access, then select a remote window from the menu bar.'
