#!/bin/zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "${0:A:h}"
fail() { print -u2 -- "$1"; exit 1; }
[[ $(uname -s) = Darwin && $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || fail '需要 macOS 14 或更高版本。'
[[ $(uname -m) = arm64 || $(uname -m) = x86_64 ]] || fail '不支持本机架构。'
[[ $EUID -ne 0 ]] || fail '请使用普通账户，不要用 sudo。'
shasum -a 256 -c SHA256SUMS
verify_app() {
    local bundle="$1"
    codesign --verify --strict --all-architectures "$bundle"
    [[ $(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist") = local.voicebridge.todesk ]] || fail '应用标识不符。'
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist") = 1.3.1 ]] || fail '应用版本不符。'
    executable="$bundle/Contents/MacOS/VoiceBridge"
    [[ -x "$executable" ]] || fail '应用缺少执行权限，请用 macOS 重新解压 ZIP。'
}
verify_app VoiceBridge.app
case "${1:-install}" in
    --check) print '已通过包内校验。未安装、未启动。'; exit 0 ;;
    install) root="$HOME/Applications" ;;
    *) fail '仅支持 --check 或 install。' ;;
esac
dest="$root/VoiceBridge.app"
for p in "$dest" /Applications/VoiceBridge.app; do
    [[ ! -e "$p" && ! -L "$p" ]] || fail "已有应用 $p，未覆盖。请核实版本后再决定是否升级。"
done
if pgrep -x -u "$UID" VoiceBridge >/dev/null 2>&1; then
    fail '已有 VoiceBridge 在运行，未安装。请先核对版本。'
elif [[ $? -ne 1 ]]; then
    print -u2 '当前环境无法查看进程，打开应用前请手动确认没有其他 VoiceBridge 在运行。'
fi
mkdir -p "$root"
stage=$(mktemp -d "$root/.VoiceBridge-Install.XXXXXXXX")
ditto VoiceBridge.app "$stage/VoiceBridge.app"
verify_app "$stage/VoiceBridge.app"
mv -n "$stage/VoiceBridge.app" "$root/"
[[ ! -e "$stage/VoiceBridge.app" ]] || fail "目标已存在，未覆盖。暂存目录为 $stage"
rmdir "$stage"
verify_app "$dest"
print "安装完成，尚未启动。请从访达打开 $dest"
print '首次启动会尝试注册登录项。请授权辅助功能和输入监控，然后在菜单栏设置远控窗口。'
