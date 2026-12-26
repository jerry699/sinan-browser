#!/bin/bash
# W5 收藏夹智能整理的生命周期：真 store + 桩生成器，无 CEF、模型或原生 UI。
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-w5-favorites.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" Sources/Cra/Perf/Perf.swift \
  Sources/Cra/Services/Import/*.swift \
  Sources/Cra/Services/SidebarStore.swift Packages/CraCore/Sources/CraCore/L10n*.swift Sources/Cra/Services/SidebarIntegrity.swift Sources/Cra/Services/Persistence.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Cra/Services/FaviconCache.swift Sources/Cra/Services/SafeStorage.swift Sources/Cra/App/EngineFramework.swift \
  Sources/Cra/Services/CraLog.swift Sources/Cra/Services/Scheduler.swift \
  Sources/Cra/Services/TidyTabsService.swift Sources/Cra/Services/TidyTabsModel.swift Sources/Cra/Services/TidyGroupNamesService.swift Sources/Cra/Services/W5FavoritesService.swift \
  Sources/Cra/Services/MaxLocal.swift Sources/Cra/Services/LocalRuntime.swift Sources/Cra/Services/MaxProvider.swift Sources/Cra/Services/ModelDownloader.swift \
  Tests/Support/ManualScheduler.swift \
  Tests/W5FavoritesTests.swift -o "$TEST_DIR/w5-favorites-tests"
# 自己的数据目录：不设的话记忆/信号会写进本机真实的司南数据（test-store.sh 同款教训）。
CRA_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/w5-favorites-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/w5-favorites-tests" "$CRA_TEST_KEEP/"
