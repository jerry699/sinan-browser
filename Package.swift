// swift-tools-version:5.10
import PackageDescription
import Foundation

// Cra builds on Chrome's own framework (docs/chromium-engine.md): CraEngine is only the bridge's header, implemented
// inside the framework, which CRA_ENGINE_FRAMEWORKS holds (vendor/engine from scripts/fetch-engine.sh by default,
// or the Cra.app/Contents/Frameworks of a scripts/build-chromium.sh build). Chrome's own helpers come with it.
let engineFrameworks = Context.environment["CRA_ENGINE_FRAMEWORKS"] ?? "\(Context.packageDirectory)/vendor/engine"

// Sparkle, the updater framework Arc ships, lives in vendor/sparkle (scripts/fetch-sparkle.sh);
// scripts/build.sh copies Sparkle.framework into Cra.app/Contents/Frameworks.
let sparkleRoot = "\(Context.packageDirectory)/vendor/sparkle"

// 司南（fork）: llama.cpp's static libraries, built for the host CPU (x86_64 + AVX2/FMA on Intel) by
// scripts/build-llama.sh with the same macOS 14 deployment target as the app (Accelerate,
// Metal off): the local model process. scripts/build.sh puts the helper in the app's MacOS folder.
let llamaRoot = "\(Context.packageDirectory)/vendor/llama.cpp"
let llamaBuild = Context.environment["CRA_LLAMA_BUILD"] ?? "\(llamaRoot)/build"
// LLAMA_NO_BLAS=1（CI 的 ARM 原生档）不产 ggml-blas：库里存在才链接，跟随 build-llama.sh。
let llamaBlasLib = "\(llamaBuild)/ggml/src/ggml-blas/libggml-blas.a"
let llamaBlas = FileManager.default.fileExists(atPath: llamaBlasLib) ? ["\(llamaBlasLib)"] : []

// whisper.cpp's static libraries, built for the host CPU by scripts/build-whisper.sh
// (Accelerate for BLAS, Metal off): the transcription process. Same layout as llama's.
let whisperRoot = "\(Context.packageDirectory)/vendor/whisper.cpp"
let whisperBuild = Context.environment["CRA_WHISPER_BUILD"] ?? "\(whisperRoot)/build"

let package = Package(
    name: "Cra",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Cra", targets: ["Cra"]),
        .executable(name: "CraPluginHost", targets: ["CraPluginHost"]),
        // 司南（fork）: Started by Cra for Tidy Tab Titles on a Mac without Apple Intelligence.
        .executable(name: "CraInferenceHelper", targets: ["CraInferenceHelper"]),
        // Started by Cra for transcription of downloaded audio/video.
        .executable(name: "CraWhisper", targets: ["CraWhisper"]),
        .executable(name: "CraPinchHelper", targets: ["CraPinchHelper"]),
        // Loaded by the Dock, not by Cra; scripts/build.sh wraps it in
        // Cra.app/Contents/PlugIns/CraDockTile.docktileplugin.
        .library(name: "CraDockTile", type: .dynamic, targets: ["CraDockTile"]),
    ],
    // Models and decisions that need no AppKit or engine, with tests that run without vendor/engine.
    dependencies: [.package(path: "Packages/CraCore")],
    targets: [
        .executableTarget(name: "CraPluginHost", path: "Sources/CraPluginHost",
                          linkerSettings: [.linkedFramework("JavaScriptCore")]),
        // 司南（fork）: The 司南 menu extension's native messaging host: one framed request per launch,
        // forwarded to the running browser as a pending file (SinanMenuBridge).
        .executableTarget(name: "CraNativeHost", path: "Sources/CraNativeHost"),
        // Local model process: llama.cpp's static libraries, no network, exits when idle.
        .executableTarget(
            name: "CraInferenceHelper",
            path: "Sources/CraInferenceHelper",
            cxxSettings: [.unsafeFlags([
                "-I", "\(llamaRoot)/include",
                "-I", "\(llamaRoot)/ggml/include",
                "-O2",
            ])],
            linkerSettings: [
                .unsafeFlags([
                    // Explicit .a paths: the linker reads "-llama" as -l + "lama".
                    "\(llamaBuild)/src/libllama.a",
                    "\(llamaBuild)/ggml/src/libggml.a",
                    "\(llamaBuild)/ggml/src/libggml-cpu.a",
                ] + llamaBlas + [
                    "\(llamaBuild)/ggml/src/libggml-base.a",
                    "-framework", "Accelerate", "-framework", "Foundation",
                ]),
                .linkedLibrary("c++"),
            ]
        ),
        // Transcription process: whisper.cpp's static libraries, no network, one-shot.
        .executableTarget(
            name: "CraWhisper",
            path: "Sources/CraWhisper",
            cxxSettings: [.unsafeFlags([
                "-I", "\(whisperRoot)/include",
                // whisper.cpp v1.9.6 起 ggml.h 搬进 ggml/include（whisper.h 直接 include 它）。
                "-I", "\(whisperRoot)/ggml/include",
                "-O2",
            ])],
            linkerSettings: [
                .unsafeFlags([
                    "\(whisperBuild)/src/libwhisper.a",
                    "\(whisperBuild)/ggml/src/libggml.a",
                    "\(whisperBuild)/ggml/src/libggml-base.a",
                    "\(whisperBuild)/ggml/src/libggml-cpu.a",
                    "\(whisperBuild)/ggml/src/ggml-blas/libggml-blas.a",
                    "-framework", "Accelerate", "-framework", "Foundation",
                ]),
                .linkedLibrary("c++"),
            ]
        ),
        // Takes pinches over Picture in Picture while another app is in front; scripts/pinch-helper.sh wraps it in
        // Cra.app/Contents/Helpers/CraPinchHelper.app. It compiles its one file of CraCore through a symlink: linked
        // with all of CraCore it was 23 MB.
        .executableTarget(name: "CraPinchHelper", path: "Sources/CraPinchHelper"),
        // The bridge lives in Chrome's framework (engine/chromium/cra/bridge.mm); this target is its header.
        .target(
            name: "CraEngine",
            path: "Sources/CraEngine",
            exclude: ["CraContentBlocker.h"],
            sources: ["ChromiumEngine.m", "ChildWindowAttach.m", "ExceptionDiagnostics.m"],
            publicHeadersPath: "include",
            linkerSettings: [
                // Weak, as Sparkle below: `Cra --mcp`, the agents' stdio bridge (MCPConnection.bridge), needs neither, and an
                // agent that runs it inside its own sandbox may not map code from Cra.app; a strong link aborted it in dyld
                // before main (crash-mcp-bridge-sandboxed-launch). The browser itself always finds both in its bundle.
                .unsafeFlags(["-F", engineFrameworks, "-Xlinker", "-weak_framework", "-Xlinker", "Cra Framework"]),
                .linkedFramework("AppKit"),
            ]
        ),
        // Dock tile plug-in: keeps the icon picked in Settings after Cra quits.
        .target(
            name: "CraDockTile",
            path: "Sources/CraDockTile",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        // The browser itself: AppKit window, SwiftUI sidebar and command bar.
        .executableTarget(
            name: "Cra",
            dependencies: ["CraEngine", .product(name: "CraCore", package: "CraCore")],
            path: "Sources/Cra",
            swiftSettings: [.unsafeFlags(["-F", sparkleRoot]), .unsafeFlags(["-Onone"], .when(configuration: .debug))],
            linkerSettings: [.unsafeFlags(["-F", sparkleRoot, "-Xlinker", "-weak_framework", "-Xlinker", "Sparkle",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ],
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx20
)
