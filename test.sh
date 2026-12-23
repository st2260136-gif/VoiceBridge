#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/Source"
out=$(mktemp -d "${TMPDIR:-/tmp}/VoiceBridge-tests.XXXXXXXX")
/usr/bin/swiftc -swift-version 5 -module-cache-path "$out/cache" Logic.swift Tests.swift -o "$out/tests"
"$out/tests"
