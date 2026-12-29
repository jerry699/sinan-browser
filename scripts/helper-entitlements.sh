#!/bin/bash
# scripts/helper-entitlements.sh <helper .app>: the entitlements file a helper is signed with, or nothing for none.
# Chrome's set (chrome/installer/mac/signing/parts.py), not CEF's cefclient set every helper and the app carried until
# 1.0.0 (#1793): JIT for the Renderer and GPU helpers only, library validation off for the plain helper, which loads
# the Google-signed Widevine CDM, and no exceptions for the rest. scripts/check-hardened-runtime.sh holds a signed build
# to it. Used by build.sh, dev.sh and test-update.sh, for Chrome's helpers.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# 司南（fork，0.3.14）：引擎 helper 改名「司南 App (…)」（scripts/rename-helpers.py）；旧名模式保留
# 给旧包/测试 fixture（如 test-update.sh 的 CraTest 重命名）。
case "$(basename "${1:?usage: helper-entitlements.sh <helper .app>}")" in
  *" App (Renderer).app" | *" App (GPU).app" | *" App (Web Page Renderer).app" | *" App (Graphics GPU).app" | \
  *" Helper (Renderer).app" | *" Helper (GPU).app" | *" Helper (Aperitif Renderer).app" | *" Helper (Aperitif GPU).app")
    echo "$ROOT/resources/CraHelperJIT.entitlements" ;;
  *" App.app" | *" App (Services).app" | *" App (Plugin).app" | \
  *" Helper.app" | *" Helper (Aperitif).app" | *" Helper (Plugin).app")
    echo "$ROOT/resources/CraHelperPlugin.entitlements" ;;
esac
