#!/bin/bash
# Builds Cra.app into build/Cra.app.
#   scripts/build.sh            release build; 司南（fork）：默认固定自签证书（防火墙按证书认应用，
#                               用户首装允许后跨更新不再弹）；无证书的机器退回 ad-hoc
#   scripts/build.sh debug      debug build
#   CRA_SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh
#                               distributable build (see docs/release.md)
#   CRA_PROVISIONING_PROFILE=<path> (with CRA_SIGN_IDENTITY)
#                               adds the passkey entitlements the profile grants
#   CRA_INSTALL_DIR=<dir> scripts/build.sh
#                               also copies the app to <dir>/Cra.app
#   CRA_ARCH=x86_64 scripts/build.sh
#                               builds for the other CPU (arm64 or x86_64) into
#                               build/<arch>/Cra.app, with that CPU's engine in
#                               vendor/engine-<arch> and SwiftPM's files in build/swiftpm-engine-<arch>
# Cra runs on Chrome's own framework with Cra's layer (docs/chromium-engine.md), the engine
# scripts/fetch-engine.sh downloads into vendor/engine (vendor/engine-<arch> for the other CPU).
#   CRA_ENGINE_OUT=~/chromium.noindex/src/out/Cra_arm64 scripts/build.sh
#                               takes the engine from a local scripts/build-chromium.sh build instead
#   CRA_ENGINE_TEST=1           a test app of its own (dk.kildahl.cra.engine, executable CraEngine,
#                               build/engine/Cra.app) that never meets an installed Cra
# Dev builds are version 0.0.0-dev and stay unregistered with LaunchServices, so
# opening Cra (or a cra:// link) always picks the installed release.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
CONFIG="${1:-release}"
VERSION="${CRA_VERSION:-0.0.0-dev}"
BUILD_NUMBER="${CRA_BUILD:-$(date +%Y%m%d%H%M)}"

# The host CPU keeps the usual paths; the other one gets its own engine, SwiftPM folder and
# app, so building it never replaces vendor/engine (worktrees share it) or build/Cra.app.
# scripts/release.sh finds the app with the same rule.
ARCH="${CRA_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64|x86_64) ;;
  *) echo "CRA_ARCH must be arm64 or x86_64, not $ARCH" >&2; exit 1 ;;
esac
if [ "$ARCH" = "$(uname -m)" ]; then
  FINAL_APP="$ROOT/build/司南.app"
else
  FINAL_APP="$ROOT/build/$ARCH/司南.app"
fi
# 司南 rebrand: the crash reporter, Activity Monitor and the process list show the
# executable's name — "Cra quit unexpectedly" was the old name in the crash dialog
# (the user's screenshot); the bundle's display name was already 司南.
EXE=司南
ENGINE_CPU=$([ "$ARCH" = x86_64 ] && echo x64 || echo arm64)
if [ -n "${CRA_ENGINE_OUT:-}" ]; then
  FRAMEWORKS="$CRA_ENGINE_OUT/Cra.app/Contents/Frameworks"
else
  ENGINE_DIR="vendor/engine$([ "$ARCH" = "$(uname -m)" ] || echo "-$ARCH")"
  ENGINE_DIR="$ENGINE_DIR" ENGINE_CPU="$ENGINE_CPU" scripts/fetch-engine.sh
  FRAMEWORKS="$ROOT/$ENGINE_DIR"
fi
export CRA_ENGINE_FRAMEWORKS="$FRAMEWORKS"  # read by Package.swift
[ -d "$CRA_ENGINE_FRAMEWORKS/Cra Framework.framework" ] || { echo "No engine in $FRAMEWORKS" >&2; exit 1; }
# Each CPU has its own SwiftPM folder.
SWIFT_ARGS=(-c "$CONFIG" --arch "$ARCH" --scratch-path "$ROOT/build/swiftpm-engine-$ARCH")
if [ "${CRA_ENGINE_TEST:-}" = 1 ]; then
  FINAL_APP="$ROOT/build/engine$([ "$ARCH" = "$(uname -m)" ] || echo "-$ARCH")/司南.app"
  EXE=CraEngine
fi
scripts/fetch-sparkle.sh

# The C helpers' static libraries are per-arch: build-llama.sh/build-whisper.sh leave the
# host CPU's in build/, the other CPU's in build-<arch>/ (Package.swift reads these).
export CRA_LLAMA_BUILD="$ROOT/vendor/llama.cpp/build$([ "$ARCH" = "$(uname -m)" ] || echo "-$ARCH")"
export CRA_WHISPER_BUILD="$ROOT/vendor/whisper.cpp/build$([ "$ARCH" = "$(uname -m)" ] || echo "-$ARCH")"

# The link step gets the SDK as -isysroot, or Cra records SDK 14.0 and gets macOS 14's windows (#876).
# check-sdk-version.sh below fails the build if any of Cra's own binaries still says otherwise.
source scripts/swift-sdk-args.sh
SWIFT_ARGS+=(--disable-index-store "${SWIFT_SDK_ARGS[@]}")
[ -n "${CRA_SWIFT_JOBS:-}" ] && SWIFT_ARGS+=(-j "$CRA_SWIFT_JOBS")
# Debug builds skip most of the Cra module nothing imports (scripts/slim-app-module.sh).
if [ "$CONFIG" = debug ]; then source scripts/slim-app-module.sh; slim_app_module; fi
# Debug builds decide what to compile again by each source's bytes, not its date: after a checkout, a branch switch or
# CI restoring the last run's folder onto a fresh clone, only the files that really changed compile (every source
# touched: 52 s -> 11 s here). Adding or removing it compiles everything once, as any change of flags does.
# 司南（fork）：file hashing is Swift 6.2's flag; an older toolchain (this Mac: 6.1.2) refuses it outright.
[ "$CONFIG" = debug ] && [ -n "$(scripts/swift-hashing-flag.sh)" ] && SWIFT_ARGS+=(-Xswiftc -enable-incremental-file-hashing)

swift build "${SWIFT_ARGS[@]}"
# Asked, never guessed: with --arch, SwiftPM's products are in <scratch>/out/Products/<Config>, and an older
# <arch>-apple-macosx folder from an earlier toolchain still holds an old Cra (scripts/lint.py swiftpm-bin-guess).
source scripts/swift-bin-path.sh
BIN="$(swift_bin_path "${SWIFT_ARGS[@]}")"

# APFS clone when on the same volume, falling back to ditto across volumes.
clone_tree() { cp -cRp "$1" "$2" 2>/dev/null || ditto "$1" "$2"; }

# Stage the bundle on the same volume as FINAL_APP (APFS CoW cloning + O(1) swap into place),
# keeping the existing Cra.app directory inode so LaunchServices doesn't launch duplicate instances.
mkdir -p "$(dirname "$FINAL_APP")"
STAGE="$(mktemp -d "$(dirname "$FINAL_APP")/.cra-stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Cra.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

# Clones (copy on write) where the volume allows: the debug binary is ~90 MB.
cp -c "$BIN/Cra" "$APP/Contents/MacOS/$EXE" 2>/dev/null || cp "$BIN/Cra" "$APP/Contents/MacOS/$EXE"
cp -c "$BIN/CraPluginHost" "$APP/Contents/MacOS/CraPluginHost" 2>/dev/null || cp "$BIN/CraPluginHost" "$APP/Contents/MacOS/CraPluginHost"
# The 司南 menu extension's native messaging host (SinanMenuBridge).
cp -c "$BIN/CraNativeHost" "$APP/Contents/MacOS/CraNativeHost" 2>/dev/null || cp "$BIN/CraNativeHost" "$APP/Contents/MacOS/CraNativeHost"
# Started on demand for local Tidy Tab Titles; exits after 60 s idle.
cp -c "$BIN/CraInferenceHelper" "$APP/Contents/MacOS/CraInferenceHelper" 2>/dev/null || cp "$BIN/CraInferenceHelper" "$APP/Contents/MacOS/CraInferenceHelper"
# One-shot transcription of downloaded media (W2): exits when the transcript is done.
if [ -f "$BIN/CraWhisper" ]; then
  cp -c "$BIN/CraWhisper" "$APP/Contents/MacOS/CraWhisper" 2>/dev/null || cp "$BIN/CraWhisper" "$APP/Contents/MacOS/CraWhisper"
fi
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/Info.plist > "$APP/Contents/Info.plist"
# CRA_BUNDLE_ID builds under another identifier: a test build signed with one's own team and
# a provisioning profile for it (docs/release.md, "iCloud sync"). The data folder stays Cra's,
# so run such a build with CRA_DATA_DIR.
[ -n "${CRA_BUNDLE_ID:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $CRA_BUNDLE_ID" "$APP/Contents/Info.plist"
# Only release builds (scripts/release.sh) check the update feed; a dev build would
# otherwise replace itself with the latest release. Intel copies have their own feed,
# since each update archive holds one CPU's app (scripts/appcast.sh).
[ "$ARCH" = x86_64 ] && /usr/libexec/PlistBuddy -c "Set :SUFeedURL https://github.com/jerry699/sinan-browser/releases/latest/download/appcast-intel.xml" "$APP/Contents/Info.plist"
[ "${CRA_RELEASE:-}" = 1 ] || /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist"
# Google API key for Safe Browsing (docs/release.md); the engine hands it to Chromium.
[ -n "${CRA_GOOGLE_API_KEY:-}" ] && /usr/libexec/PlistBuddy -c "Add :CraGoogleAPIKey string $CRA_GOOGLE_API_KEY" "$APP/Contents/Info.plist"
if [ "$EXE" = CraEngine ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier cn.sinanbrowser.sinan.engine" "$APP/Contents/Info.plist"
fi
# The executable's name must match Info.plist or macOS shows the stale one everywhere.
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXE" "$APP/Contents/Info.plist"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
# 司南（fork）的图标走自己的 .icns（印章图），不用上游的 Icon Composer 管线：
# 上游从 resources/AppIcon.icon 经 compile-app-icon.sh（需 Xcode 26 的 ictool）产出
# Assets.car + AppIcon.icns，再由 layered-app-icons.sh 合成「标记 + 背景」的各种图标；
# fork 的 AppIcon.icon 是 Cra 的图，编出来会顶掉司南的印章，且本机没有 ictool。
[ -f resources/AppIcon.icns ] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The AppleScript dictionary (Arc's, same terms and codes: Info.plist OSAScriptingDefinition).
cp resources/Cra.sdef "$APP/Contents/Resources/Cra.sdef"
[ -d resources/web ] && cp -R resources/web "$APP/Contents/Resources/web"
[ -d resources/brand ] && cp -R resources/brand "$APP/Contents/Resources/brand" &&
  rm -f "$APP/Contents/Resources/brand/cra-mark.png" "$APP/Contents/Resources/brand/cra-mark.svg"
[ -d resources/blocklist ] && cp -R resources/blocklist "$APP/Contents/Resources/blocklist" &&
  # domains.txt and filters.txt are iOS-only (iOS/Cra/Blocking/ContentBlocker.swift); macOS loads adaway.txt and anudeep.txt.
  rm -f "$APP/Contents/Resources/blocklist/domains.txt" "$APP/Contents/Resources/blocklist/filters.txt"
[ -d resources/browsers ] && cp -R resources/browsers "$APP/Contents/Resources/browsers"
[ -d resources/app-icons ] && cp -R resources/app-icons "$APP/Contents/Resources/app-icons"
[ -d resources/licenses ] && cp -R resources/licenses "$APP/Contents/Resources/licenses"
# Cra's own text in other languages (#240): every language's file, shipped or not (shipped.txt says which).
cp -R resources/l10n "$APP/Contents/Resources/l10n"
# macOS asks for a permission in the words of <language>.lproj/InfoPlist.strings, which it reads itself.
python3 -I scripts/l10n.py infoplist resources/Info.plist "$APP/Contents/Resources"
[ -d resources/fonts ] && cp -R resources/fonts "$APP/Contents/Resources/fonts"
cp -R resources/live-folder-plugins "$APP/Contents/Resources/live-folder-plugins"

# 司南（fork，12-27）：发版默认用固定自签证书（Sinan Local Signing，登录钥匙串），不再 ad-hoc——
# ad-hoc 的 cdhash 每次构建都变，防火墙把每次更新当新应用，用户每升级一轮就被审问一遍；
# 证书锚定的指定要求稳定，用户首装允许后终身不再弹。证书不在钥匙串（别的机器、CI）时
# 退回 ad-hoc 并大声说清后果。显式设 CRA_SIGN_IDENTITY 仍最高优先（真 Developer ID 走它）。
IDENTITY="${CRA_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  if [ "${CRA_RELEASE:-}" = 1 ] && security find-certificate -c "Sinan Local Signing" >/dev/null 2>&1; then
    IDENTITY="Sinan Local Signing"
  else
    IDENTITY="-"
    [ "${CRA_RELEASE:-}" = 1 ] && echo "WARNING: release without the Sinan Local Signing certificate — ad-hoc signed, every update re-prompts the firewall" >&2
  fi
fi
REUSE_FW=0
REUSE_SPARKLE=0
FW_NAME="Cra Framework"
ENGINE_STAMP_SRC="$CRA_ENGINE_FRAMEWORKS/.cra-source"
if [ "$IDENTITY" = "-" ] && [ -f "$ENGINE_STAMP_SRC" ] && \
   [ -d "$FINAL_APP/Contents/Frameworks/$FW_NAME.framework" ] && \
   [ -d "$FINAL_APP/Contents/Frameworks/$FW_NAME.framework/Versions/Current/Helpers/司南 App.app" ] && \
   cmp -s "$ENGINE_STAMP_SRC" "$FINAL_APP/Contents/Resources/.engine-source" 2>/dev/null; then
  clone_tree "$FINAL_APP/Contents/Frameworks/$FW_NAME.framework" "$APP/Contents/Frameworks/$FW_NAME.framework"
  cp "$ENGINE_STAMP_SRC" "$APP/Contents/Resources/.engine-source"
  REUSE_FW=1
else
  clone_tree "$CRA_ENGINE_FRAMEWORKS/$FW_NAME.framework" "$APP/Contents/Frameworks/$FW_NAME.framework"
  # 司南（fork，0.3.14）：系统弹窗拿的是引擎启动 helper 时传入路径里的包目录名，而引擎二进制把
  # 7 个字面量（基名 + 路径模板 + 4 个 Aperitif 后缀）的**长度编死在代码里**（改短会让 helper
  # 全部启动失败，实测）。rename-helpers.py 做等长替换 + helper 目录/可执行/Info.plist 改名换
  # CFBundleIdentifier（cn.sinanbrowser.helper.*）→ 防火墙弹窗显示「司南 App (Services)」，且
  # 旧 ad-hoc 时代的条目（共用 dk.kildahl.cra.helper）不再撞车。幂等；异常（次数不为 1 等）失败。
  python3 -I "$ROOT/scripts/rename-helpers.py" "$APP/Contents/Frameworks/$FW_NAME.framework"
  # Chrome's helpers name Chromium's icon in an asset catalog, which macOS prefers to their app.icns (Cra's, from
  # engine/chromium/apply.sh): without the catalog they show Cra's icon in notifications and their prompt.
  for helper in "$APP/Contents/Frameworks/$FW_NAME.framework/Versions/"*/Helpers/*.app; do
    rm -f "$helper/Contents/Resources/Assets.car"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$helper/Contents/Info.plist" 2>/dev/null || true
    # 司南 rebrand: CFBundleName/DisplayName are what notifications/About read; the firewall prompt
    # takes the bundle directory name, which rename-helpers.py already turned into 司南 App (…).
    /usr/libexec/PlistBuddy -c "Set :CFBundleName 司南浏览器" -c "Set :CFBundleDisplayName 司南浏览器" \
      "$helper/Contents/Info.plist" 2>/dev/null || true
      [ -f "$helper/Contents/Resources/app.icns" ] && cp resources/AppIcon.icns "$helper/Contents/Resources/app.icns"
  done
  # What the next ad-hoc build compares to reuse this signed copy; never in a Developer ID build.
  if [ "$IDENTITY" = "-" ] && [ -f "$ENGINE_STAMP_SRC" ]; then cp "$ENGINE_STAMP_SRC" "$APP/Contents/Resources/.engine-source"; fi
fi
# 司南（fork，0.3.14）闸门：两种框架来路（复用 / 新克隆）都必须是 8 个新名 helper + 引擎字面量已换。
python3 -I "$ROOT/scripts/rename-helpers.py" --verify-only "$APP/Contents/Frameworks/$FW_NAME.framework"
# Sparkle's XPC services are only for sandboxed apps; Cra uses Autoupdate and Updater.app.
if [ "$IDENTITY" = "-" ] && [ -f "$ROOT/vendor/sparkle/VERSION" ] && \
   [ -d "$FINAL_APP/Contents/Frameworks/Sparkle.framework" ] && \
   cmp -s "$ROOT/vendor/sparkle/VERSION" "$FINAL_APP/Contents/Resources/.sparkle-version" 2>/dev/null; then
  clone_tree "$FINAL_APP/Contents/Frameworks/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
  cp "$ROOT/vendor/sparkle/VERSION" "$APP/Contents/Resources/.sparkle-version"
  REUSE_SPARKLE=1
else
  # Also drop SDK headers/modules and thin universal Mach-O binaries to this build's single ARCH.
  SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
  clone_tree "$ROOT/vendor/sparkle/Sparkle.framework" "$SPARKLE_FW"
  rm -rf "$SPARKLE_FW/Versions/B/XPCServices" "$SPARKLE_FW/XPCServices" \
         "$SPARKLE_FW/Versions/B/Headers" "$SPARKLE_FW/Headers" \
         "$SPARKLE_FW/Versions/B/PrivateHeaders" "$SPARKLE_FW/PrivateHeaders" \
         "$SPARKLE_FW/Versions/B/Modules" "$SPARKLE_FW/Modules"
  for sbin in "$SPARKLE_FW/Versions/B/Sparkle" \
              "$SPARKLE_FW/Versions/B/Autoupdate" \
              "$SPARKLE_FW/Versions/B/Updater.app/Contents/MacOS/Updater"; do
    if [ -f "$sbin" ] && lipo -info "$sbin" 2>/dev/null | grep -q "Architectures in the fat file"; then
      lipo "$sbin" -thin "$ARCH" -output "$sbin.thin" && mv "$sbin.thin" "$sbin"
    fi
  done
  if [ "$IDENTITY" = "-" ] && [ -f "$ROOT/vendor/sparkle/VERSION" ]; then cp "$ROOT/vendor/sparkle/VERSION" "$APP/Contents/Resources/.sparkle-version"; fi
fi

# The Dock tile plug-in (Info.plist NSDockTilePlugIn), a SwiftPM dynamic library in a bundle.
DOCK_TILE="$APP/Contents/PlugIns/CraDockTile.docktileplugin"
mkdir -p "$DOCK_TILE/Contents/MacOS"
cp "$BIN/libCraDockTile.dylib" "$DOCK_TILE/Contents/MacOS/CraDockTile"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/DockTile-Info.plist > "$DOCK_TILE/Contents/Info.plist"

# The app that takes pinches over Picture in Picture while another app is in front (#2400).
PINCH_HELPER="$APP/Contents/Helpers/CraPinchHelper.app"
scripts/pinch-helper.sh "$BIN/CraPinchHelper" "$APP" "$VERSION" "$BUILD_NUMBER"

# Every executable must run on the CPU this build is for (Sparkle was thinned above).
for exe in "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/CraPluginHost" \
           "$APP/Contents/MacOS/CraNativeHost" "$APP/Contents/MacOS/CraInferenceHelper" "$APP/Contents/MacOS/CraWhisper" \
           "$DOCK_TILE/Contents/MacOS/CraDockTile" \
           "$DOCK_TILE/Contents/MacOS/CraDockTile" "$PINCH_HELPER/Contents/MacOS/CraPinchHelper" \
           "$APP/Contents/Frameworks/$FW_NAME.framework/$FW_NAME" \
           "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"; do
  [ -e "$exe" ] || continue
  lipo "$exe" -verify_arch "$ARCH" || { echo "$exe has no $ARCH code: $(lipo -archs "$exe")" >&2; exit 1; }
done
if [ "$CONFIG" = release ]; then
  scripts/strip-release-binaries.sh "$STAGE/dSYMs" \
    --exec "$APP/Contents/MacOS/$EXE" \
    --exec "$APP/Contents/MacOS/CraPluginHost" \
    --exec "$PINCH_HELPER/Contents/MacOS/CraPinchHelper" \
    --dylib "$DOCK_TILE/Contents/MacOS/CraDockTile"
fi
# Three checks that only read Cra's own binaries, at once; the build fails after all three if any failed.
CHECK_PIDS=()
# Cra's own binaries carry the SDK they were built with, so AppKit gives them this macOS's windows (#876).
scripts/check-sdk-version.sh "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/CraPluginHost" \
  "$DOCK_TILE/Contents/MacOS/CraDockTile" "$PINCH_HELPER/Contents/MacOS/CraPinchHelper" & CHECK_PIDS+=($!)
# No call to a symbol a beta of the newest macOS can lack: 0.1.59's Date <= crashed on a macOS 27.2 beta.
scripts/check-weak-imports.sh "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/CraPluginHost" \
  "$DOCK_TILE/Contents/MacOS/CraDockTile" "$PINCH_HELPER/Contents/MacOS/CraPinchHelper" & CHECK_PIDS+=($!)
# Agents run `Cra --mcp` in their own sandbox, where nothing from Cra.app may be mapped (crash-mcp-bridge-sandboxed-launch).
# A binary that already passed isn't launched again (about 2 s of a build with nothing changed); a release always launches it.
MCP_STAMP=()
[ "${CRA_RELEASE:-}" = 1 ] || MCP_STAMP=(--stamp "$ROOT/build/.mcp-bridge-launch-passed")
# A binary for the other CPU launches under Rosetta, which took 4-5 min on CI for this one launch. What it checks is how
# Package.swift links (the same for both CPUs), so a debug build for the other CPU leaves it to the host's build.
# 司南（fork）：Intel 主机没有跑 arm64 二进制的 Rosetta——交叉的 release 构建也跳过该启动
# 检查（它查的是 Package.swift 的弱链接，两个 CPU 相同，宿主 CPU 的构建会查）。
if [ "$ARCH" != "$(uname -m)" ] && [ "$(uname -m)" = x86_64 ]; then
  echo "check-mcp-bridge-launch: not launched for a $ARCH build on $(uname -m) (no Rosetta for arm64 on Intel); the $(uname -m) build checks it"
elif [ "${CRA_RELEASE:-}" = 1 ] || [ "$ARCH" = "$(uname -m)" ]; then
  scripts/check-mcp-bridge-launch.sh ${MCP_STAMP[@]+"${MCP_STAMP[@]}"} "$APP/Contents/MacOS/$EXE" & CHECK_PIDS+=($!)
else
  echo "check-mcp-bridge-launch: not launched for a $ARCH debug build on $(uname -m) (Rosetta); the $(uname -m) build checks it"
fi
CHECKS_FAILED=0
for pid in "${CHECK_PIDS[@]}"; do wait "$pid" || CHECKS_FAILED=1; done
[ "$CHECKS_FAILED" = 0 ] || exit 1

# SwiftPM links Cra's own binaries with an rpath into the toolchain that built them
# (/Applications/Xcode….app/…/usr/lib/swift-6.2/macosx, for back-deployed Swift libraries Cra doesn't load).
# Sparkle loads through @rpath, so that path comes first: syspolicy_check calls it a fatal "Bad Load Command" and
# macOS's malware check could fail on a Mac without that Xcode (GitHub #720, 0.1.54 for Intel). It goes before
# signing; nothing in the bundle may point outside it and the system after that.
scripts/check-load-paths.sh --strip "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/CraPluginHost" \
  "$APP/Contents/MacOS/CraNativeHost" "$APP/Contents/MacOS/CraInferenceHelper" "$APP/Contents/MacOS/CraWhisper" \
  "$DOCK_TILE/Contents/MacOS/CraDockTile" "$PINCH_HELPER/Contents/MacOS/CraPinchHelper"
scripts/check-load-paths.sh "$APP"

# Every app in the bundle shows Cra's icon. macOS takes a bundle's icon from its asset catalog (CFBundleIconName)
# before its .icns, and Chrome's alerts helpers carry Chromium's: the "Cra" notification prompt and every page's
# notification showed Chromium's icon (0.1.44, a user's screenshot). Cra.app's own catalog is Cra's icon (#739).
# 司南（fork）：图标是 .icns，没有 asset catalog —— 上游那条 Assets.car 校验不适用。
for plist in $(find "$APP" -path '*.app/Contents/Info.plist' | tr ' ' '\001'); do
  plist="$(tr '\001' ' ' <<<"$plist")"
  [ "$plist" = "$APP/Contents/Info.plist" ] && continue
  if /usr/libexec/PlistBuddy -c "Print :CFBundleIconName" "$plist" >/dev/null 2>&1 ||
     [ -e "$(dirname "$plist")/Resources/Assets.car" ]; then
    echo "An app in the bundle takes its icon from an asset catalog, not Cra's .icns: ${plist#"$APP"/}" >&2
    exit 1
  fi
done

# FinderInfo and a file provider's xattrs (a vendor/ tree under ~/Documents picks
# them up on extraction) make codesign reject a framework; they mean nothing here.
xattr -cr "$APP"

# Code signing, innermost first. Default: release builds take the stable self-signed
# certificate (see the block at IDENTITY above), anything else ad-hoc; set CRA_SIGN_IDENTITY to a
# "Developer ID Application: …" identity for a distributable build with the
# hardened runtime, timestamps and Chrome's per-helper entitlements (scripts/helper-entitlements.sh). scripts/release.sh
# then notarizes the result.
sign() {  # sign <path> [entitlements]
  local target="$1" ent="${2:-}"
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$target"
  else
    # 本地自签身份（CRA_SIGN_TIMESTAMP 未设）：不带 --options runtime——生产包（ad-hoc）也从不带，
    # 引擎在无权利的加固运行时下启动即段错误（12-24 测试版实测 SIGSEGV）；自签身份要的只是
    # 证书锚定的指定要求（防火墙/隐私不再每构建重问）。真 Developer ID 分发设
    # CRA_SIGN_TIMESTAMP=rfc3161：加固运行时 + 时间戳 + 公证检查全开。
    if [ "${CRA_SIGN_TIMESTAMP:-}" = rfc3161 ]; then
      local args=(--force --sign "$IDENTITY" --options runtime --timestamp)
      [ -n "$ent" ] && args+=(--entitlements "$ent")
      codesign "${args[@]}" "$target"
    else
      codesign --force --sign "$IDENTITY" --timestamp=none "$target"
    fi
  fi
}
SIGN_MAX=$([ "$IDENTITY" = "-" ] && sysctl -n hw.ncpu || echo 4)
SIGN_PIDS=()
sign_bg() {
  while [ "${#SIGN_PIDS[@]}" -ge "$SIGN_MAX" ]; do
    wait "${SIGN_PIDS[0]}"
    SIGN_PIDS=("${SIGN_PIDS[@]:1}")
  done
  sign "$@" &
  SIGN_PIDS+=($!)
}
sign_wait() {
  local pid
  for pid in "${SIGN_PIDS[@]+"${SIGN_PIDS[@]}"}"; do wait "$pid"; done
  SIGN_PIDS=()
}
FW="$APP/Contents/Frameworks/$FW_NAME.framework"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# Wave 1: independent innermost Mach-Os and helpers.
if [ "$REUSE_FW" = 0 ]; then
  # The slash: Chrome's framework is versioned, Libraries is a symlink to Versions/<version>/Libraries, and find
  # doesn't descend a symlinked start point.
  while IFS= read -r -d '' lib; do sign_bg "$lib"; done < <(find "$FW/Libraries/" -name '*.dylib' -print0 2>/dev/null)
  # Chrome's helpers and tools inside the framework, before the framework itself.
  for h in "$FW"/Versions/Current/Helpers/*; do
    case "$h" in
      *.app) sign_bg "$h" "$("$ROOT/scripts/helper-entitlements.sh" "$h")" ;;  # Renderer, GPU: JIT; plain: Widevine (#1793)
      *) sign_bg "$h" ;;                                               # crashpad handler, app-mode loader
    esac
  done
fi
if [ "$REUSE_SPARKLE" = 0 ]; then
  sign_bg "$SPARKLE/Versions/B/Autoupdate"
  sign_bg "$SPARKLE/Versions/B/Updater.app"
fi
sign_bg "$APP/Contents/MacOS/CraPluginHost"
sign_bg "$APP/Contents/MacOS/CraNativeHost"
sign_bg "$APP/Contents/MacOS/CraInferenceHelper"
[ -f "$APP/Contents/MacOS/CraWhisper" ] && sign_bg "$APP/Contents/MacOS/CraWhisper"
sign_bg "$DOCK_TILE"
sign_bg "$PINCH_HELPER"
sign_wait
# Wave 2: enclosing frameworks (after their inner dylibs/helpers are signed).
[ "$REUSE_FW" = 0 ] && sign_bg "$FW"
[ "$REUSE_SPARKLE" = 0 ] && sign_bg "$SPARKLE"
sign_wait
# Passkeys need entitlements only a provisioning profile can grant: the Touch ID
# keychain group ("<app id>.webauthn", engine/chromium/patches) and, once Apple approves
# it, iCloud Keychain (web-browser.public-key-credential). With
# CRA_PROVISIONING_PROFILE=<Developer ID profile> the app embeds it and claims what
# it allows; macOS refuses to launch an app that claims more. See docs/release.md.
APP_ENTITLEMENTS="$ROOT/resources/Cra.entitlements"
# Every signed release (#1670): any Mac can turn Settings ▸ Sync ▸ Sync through CloudKit on, so the profile must grant
# CloudKit and push and the signed app claim them, or the switch stays greyed out for everyone. An ad-hoc run of the
# pipeline (no identity) and CRA_SKIP_ENTITLEMENTS="<why>" (scripts/release.sh's way past its own check) skip it.
CLOUDKIT_RELEASE=0
[ "${CRA_RELEASE:-}" = 1 ] && [ "$IDENTITY" != "-" ] && [ -z "${CRA_SKIP_ENTITLEMENTS:-}" ] && CLOUDKIT_RELEASE=1
if [ -n "${CRA_PROVISIONING_PROFILE:-}" ] && [ "$IDENTITY" != "-" ]; then
  PB=/usr/libexec/PlistBuddy
  PROFILE="$STAGE/profile.plist"
  security cms -D -i "$CRA_PROVISIONING_PROFILE" -o "$PROFILE"
  APP_ID="$($PB -c "Print :Entitlements:com.apple.application-identifier" "$PROFILE")"
  BUNDLE_ID="$($PB -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")"
  [ "${APP_ID#*.}" = "$BUNDLE_ID" ] || { echo "Provisioning profile is for $APP_ID, not $BUNDLE_ID" >&2; exit 1; }
  cp "$CRA_PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
  APP_ENTITLEMENTS="$STAGE/Cra.entitlements"
  cp "$ROOT/resources/Cra.entitlements" "$APP_ENTITLEMENTS"
  $PB -c "Add :com.apple.application-identifier string $APP_ID" \
      -c "Add :com.apple.developer.team-identifier string ${APP_ID%%.*}" "$APP_ENTITLEMENTS"
  # The keychain groups Chrome's own signature claims, under Cra's app id (the engine's branding names Cra's team
  # and bundle id): Touch ID passkeys (.webauthn, webauthn-keychain-access-group.patch), Google Password Manager
  # passkeys' device keys (.webauthn-uvk, EnclaveManager), device-bound sign-in keys (.unexportable-keys) and
  # Secure Payment Confirmation (.secure-payment-confirmation). Without them those parts of Chromium fail on the
  # keychain. Ardia claims the same; the profile grants "<team>.*".
  if $PB -c "Print :Entitlements:keychain-access-groups" "$PROFILE" >/dev/null 2>&1; then
    $PB -c "Add :keychain-access-groups array" "$APP_ENTITLEMENTS"
    i=0
    for group in webauthn webauthn-uvk unexportable-keys secure-payment-confirmation; do
      $PB -c "Add :keychain-access-groups:$i string $APP_ID.$group" "$APP_ENTITLEMENTS"
      i=$((i + 1))
    done
  fi
  if [ "$($PB -c "Print :Entitlements:com.apple.developer.web-browser.public-key-credential" "$PROFILE" 2>/dev/null)" = true ]; then
    $PB -c "Add :com.apple.developer.web-browser.public-key-credential bool true" "$APP_ENTITLEMENTS"
  else
    echo "Note: the provisioning profile has no web-browser.public-key-credential; iCloud Keychain passkeys stay off" >&2
  fi
  # iCloud sync (Settings ▸ General ▸ Sync) needs the container entitlements the profile grants
  # once iCloud Documents is on for the App ID. The first container is also named in Info.plist,
  # as app data: not a "Cra" folder in iCloud Drive, as Arc's and Crest's sync isn't (#1368).
  # The container is the same one, so older copies of Cra and the iPhone still sync with it.
  if CONTAINER="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:0" "$PROFILE" 2>/dev/null)"; then
    for key in com.apple.developer.ubiquity-container-identifiers com.apple.developer.icloud-container-identifiers; do
      $PB -c "Add :$key array" "$APP_ENTITLEMENTS"
      i=0
      while id="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:$i" "$PROFILE" 2>/dev/null)"; do
        $PB -c "Add :$key:$i string $id" "$APP_ENTITLEMENTS"
        i=$((i + 1))
      done
    done
    $PB -c "Add :com.apple.developer.icloud-services array" -c "Add :com.apple.developer.icloud-services:0 string CloudDocuments" "$APP_ENTITLEMENTS"
    # Sync through CloudKit records (#1670, docs/sync-cloudkit.md), which works with iCloud Drive off: the same container,
    # claimed when the profile allows CloudKit ("*" or CloudKit listed). The app uses it once Settings ▸ Sync ▸ Sync
    # through CloudKit is on (or CRA_SYNC_CLOUDKIT=1). A silent push wakes Cra when another Mac saves, once the App ID has
    # Push Notifications and the profile carries it. A release stops here when the profile grants either one not, rather
    # than leaving it out.
    [ "$CLOUDKIT_RELEASE" = 0 ] || scripts/check-cloudkit-profile.sh "$PROFILE" || exit 1
    services="$($PB -c "Print :Entitlements:com.apple.developer.icloud-services" "$PROFILE" 2>/dev/null || true)"
    if [ "$services" = "*" ] || grep -qx '[[:space:]]*CloudKit' <<<"$services"; then
      $PB -c "Add :com.apple.developer.icloud-services:1 string CloudKit" "$APP_ENTITLEMENTS"
    fi
    if $PB -c "Print :Entitlements:com.apple.developer.aps-environment" "$PROFILE" >/dev/null 2>&1; then
      $PB -c "Add :com.apple.developer.aps-environment string production" "$APP_ENTITLEMENTS"
    fi
    # A Developer ID profile grants Development and Production; a distributed build uses
    # Production, as Xcode's Developer ID export claims it.
    if $PB -c "Print :Entitlements:com.apple.developer.icloud-container-environment" "$PROFILE" >/dev/null 2>&1; then
      $PB -c "Add :com.apple.developer.icloud-container-environment string Production" "$APP_ENTITLEMENTS"
    fi
    $PB -c "Add :NSUbiquitousContainers dict" -c "Add :NSUbiquitousContainers:$CONTAINER dict" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerIsDocumentScopePublic bool false" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerName string Cra" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerSupportedFolderLevels string Any" "$APP/Contents/Info.plist"
  else
    echo "Note: the provisioning profile grants no iCloud container; iCloud sync stays off" >&2
    [ "$CLOUDKIT_RELEASE" = 0 ] || { echo "CloudKit sync: the provisioning profile grants no iCloud container" >&2; exit 1; }
  fi
elif [ "$CLOUDKIT_RELEASE" = 1 ]; then
  echo "CloudKit sync: a signed release needs CRA_PROVISIONING_PROFILE (CRA_SKIP_ENTITLEMENTS=\"<why>\" to build without)" >&2
  exit 1
fi
sign "$APP" "$APP_ENTITLEMENTS"
if [ "$CLOUDKIT_RELEASE" = 1 ]; then
  # What the signed app carries, as macOS reads it: without these CKContainer would trap, so the app stays off CloudKit.
  claimed="$(codesign -d --entitlements :- "$APP" 2>/dev/null)"
  grep -q '<string>CloudKit</string>' <<<"$claimed" && grep -q '<key>com.apple.developer.aps-environment</key>' <<<"$claimed" ||
    { echo "CloudKit sync: the signed app doesn't claim CloudKit and aps-environment" >&2; exit 1; }
fi
if [ "$IDENTITY" != "-" ]; then
  codesign --verify --deep --strict --verbose=2 "$APP"
  # No hardened-runtime exception beyond Chrome's: JIT for the Renderer and GPU helpers, Widevine's for the plain one (#1793).
  # 仅在加固运行时（真 Developer ID，CRA_SIGN_TIMESTAMP=rfc3161）下有意义；本地自签不带 runtime 标志。
  if [ "${CRA_SIGN_TIMESTAMP:-}" = rfc3161 ]; then
    scripts/check-hardened-runtime.sh "$APP"
  fi
  # What notarization checks in every Mach-O: the identity's team and a secure timestamp. --deep passes a
  # binary that still carries its build's own signature (the engine's Libraries, 0.1.44's first Release run:
  # "not signed with a valid Developer ID certificate").
  # 本地自签身份（CRA_SIGN_TIMESTAMP 未设，即 --timestamp=none）：不可公证也不需要公证，跳过这段
  # （TeamIdentifier 为空、无时间戳都是自签的常态）；真 Developer ID 分发设 CRA_SIGN_TIMESTAMP=rfc3161。
  if [ "${CRA_SIGN_TIMESTAMP:-}" = rfc3161 ]; then
  TEAM="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  unsigned=0
  while IFS= read -r -d '' bin; do
    info="$(codesign -dv --verbose=2 "$bin" 2>&1)"
    if ! grep -q "^TeamIdentifier=$TEAM$" <<<"$info" || ! grep -q '^Timestamp=' <<<"$info"; then
      echo "Not signed for notarization (team $TEAM and a secure timestamp): ${bin#"$APP"/}" >&2
      unsigned=1
    fi
  done < <(scripts/macho-files.sh "$APP")
  [ "$unsigned" = 0 ] || exit 1
  fi
fi

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
if [ -d "$FINAL_APP" ]; then
  # Keep the existing Cra.app directory inode so LaunchServices doesn't launch duplicate instances.
  # The old contents move aside first, so the app is without them only between two renames.
  mv "$FINAL_APP/Contents" "$STAGE/old-contents"
  mv "$APP/Contents" "$FINAL_APP/Contents"
else
  mv "$APP" "$FINAL_APP"
fi
if [ "$CONFIG" = release ]; then
  FINAL_DSYMS="$(dirname "$FINAL_APP")/dSYMs"
  [ ! -d "$FINAL_DSYMS" ] || mv "$FINAL_DSYMS" "$STAGE/old-dSYMs"
  mv "$STAGE/dSYMs" "$FINAL_DSYMS"
fi
# The stage (with the old app, ~450 MB) is deleted in the background: nothing reads it again.
trap - EXIT
rm -rf "$STAGE" </dev/null >/dev/null 2>&1 &
"$LSREGISTER" -u "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP"

# Optional copy outside ~/Documents (an app that runs from Documents makes macOS ask
# for folder access and blocks the main thread until answered).
if [ -n "${CRA_INSTALL_DIR:-}" ]; then
  INSTALL_APP="$CRA_INSTALL_DIR/司南.app"
  scripts/install-app.sh "$FINAL_APP" "$CRA_INSTALL_DIR"
  "$LSREGISTER" -u "$INSTALL_APP" >/dev/null 2>&1 || true
  echo "Installed $INSTALL_APP"
fi
