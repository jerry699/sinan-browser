#!/bin/bash
# Build (if needed) and launch Cra. Pass --rebuild to force a build.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" = "--rebuild" ] || { [ ! -d build/司南.app ] && [ ! -d build/Cra.app ]; }; then scripts/build.sh "${2:-release}"; fi
env -u ELECTRON_RUN_AS_NODE open -n "$(ls -d build/司南.app build/Cra.app 2>/dev/null | head -1)" --args "${@:3}"
