#!/bin/bash
# 司南（fork）：prints -enable-incremental-file-hashing when this Mac's Swift takes it, nothing when it doesn't.
#
# Upstream builds CraCore and debug builds by each file's bytes with that flag (Swift 6.2 / Xcode 26 and later, the
# toolchain its CI has). This Mac has CLT 16.4 / Swift 6.1.2, which doesn't know the flag and refuses to build at all
# ("error: unknown argument"), so every use site asks here first: scripts/build.sh, scripts/harness-cracore.sh,
# scripts/coverage.py, scripts/harness-cache/xcrun. Answered by a real one-file compile, not by grepping -help, and
# kept in build/ per Swift version (a toolchain update changes the version line).
#
# /usr/bin/xcrun, never `xcrun`: scripts/test-harness-cache.sh puts the cache shim (scripts/harness-cache/xcrun) on
# PATH as xcrun, and the shim asks this script — a PATH lookup here called the shim again and the probe recursed
# until it hung (13 Dec 2026). CRA_HASHING_PROBE=1 is the same guard from the other side: a shim reached while this
# script compiles says no rather than asking again.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
version="$(/usr/bin/xcrun swiftc --version 2>&1 | shasum | cut -c1-12)"
cache="build/.swift-hashing-flag"
if [ -f "$cache" ] && [ -f "$cache.key" ] && [ "$(cat "$cache.key")" = "$version" ]; then
  cat "$cache"; exit 0
fi
mkdir -p build
probe="$(mktemp -d /tmp/cra-hashing-probe.XXXXXX)"
printf 'let craHashingProbe = 1\n' > "$probe/probe.swift"
answer=""
if CRA_HASHING_PROBE=1 /usr/bin/xcrun swiftc -enable-incremental-file-hashing -c "$probe/probe.swift" -o "$probe/probe.o" >/dev/null 2>&1; then
  answer="-enable-incremental-file-hashing"
fi
rm -rf "$probe"
printf '%s' "$answer" > "$cache"
printf '%s' "$version" > "$cache.key"
printf '%s' "$answer"
