import AppKit
import Observation
import ServiceManagement

/// Default browser, Dock tile and login item: what Dia's onboarding step
/// (NewDefaultBrowserController: DefaultBrowserClient, DockClient,
/// LaunchAtLoginClient) and Arc's "Set as Default Browser" menu item change.
/// See docs/arc-reverse-engineering.md, "Default browser".
@MainActor
@Observable
final class SystemIntegration {
    static let shared = SystemIntegration()

    private(set) var isDefaultBrowser = false
    /// The app that opens web links now, when it is not Cra.
    private(set) var defaultBrowserURL: URL?
    private(set) var isInDock = false
    private(set) var launchesAtLogin = false
    /// The system's "change your default web browser" dialog is up.
    private(set) var isPromptingDefault = false

    var defaultBrowserName: String? {
        defaultBrowserURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    private init() {
        // 司南（fork）：首次访问不再同步查系统。三连 IPC 在冷启动时实测阻塞主线程 450 ms
        // （2026-12-05 冷启动采样：SMAppService.status 的 XPC 在系统忙时最慢）。先读上次留下的
        // 快照，再后台刷新；观察这些属性的界面会在刷新落地时自己更新。
        if let s = Self.snapshot() { apply(s) }
        refreshAsync()
        // The default browser and login items can change in System Settings while Cra runs.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshAsync() }
        }
    }

    private static let snapshotKey = "SystemIntegration.snapshot"

    /// The state the last refresh saw, read on the main thread at launch in place of the IPCs.
    private static func snapshot() -> (isCra: Bool, handler: URL?, docked: Bool, login: Bool)? {
        guard let d = UserDefaults.standard.dictionary(forKey: snapshotKey),
              let isCra = d["default"] as? Bool, let docked = d["dock"] as? Bool, let login = d["login"] as? Bool else { return nil }
        return (isCra, (d["handler"] as? String).flatMap(URL.init(fileURLWithPath:)), docked, login)
    }

    private static func save(_ s: (isCra: Bool, handler: URL?, docked: Bool, login: Bool)) {
        var d: [String: Any] = ["default": s.isCra, "dock": s.docked, "login": s.login]
        if let handler = s.handler { d["handler"] = handler.path }
        UserDefaults.standard.set(d, forKey: snapshotKey)
    }

    /// 系统状态三连查询（LaunchServices + Dock 持久列表 + SMAppService）全是系统 IPC，
    /// 同步跑在菜单校验里 = "司南菜单比别的菜单慢半拍"（2026-12-03 用户实测——只有
    /// 司南菜单带 setDefaultBrowser 这一项）。校验读缓存；刷新走后台，didBecomeActive
    /// 里的周期刷新兜底时效。
    nonisolated private static func readSystemState() -> (isCra: Bool, handler: URL?, docked: Bool, login: Bool) {
        let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let isCra = handler.flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier
        let docked = Dock.contains(bundleID: Bundle.main.bundleIdentifier ?? "", in: Dock.persistentApps())
        let login = SMAppService.mainApp.status == .enabled
        return (isCra, isCra ? nil : handler, docked, login)
    }

    private func apply(_ s: (isCra: Bool, handler: URL?, docked: Bool, login: Bool)) {
        if isDefaultBrowser != s.isCra { isDefaultBrowser = s.isCra }
        if defaultBrowserURL != s.handler { defaultBrowserURL = s.handler }
        if isInDock != s.docked { isInDock = s.docked }
        if launchesAtLogin != s.login { launchesAtLogin = s.login }
        Self.save(s)
    }

    func refresh() {
        apply(Self.readSystemState())
    }

    private var refreshInFlight = false
    /// 菜单校验用的异步版：立即返回缓存值，后台查完再落（同一时刻只放一个在飞）。
    func refreshAsync() {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let s = Self.readSystemState()
            await MainActor.run { [weak self] in
                self?.apply(s)
                self?.refreshInFlight = false
            }
        }
    }

    /// Asks macOS to make Cra the default browser; the system shows its own
    /// confirmation, and declining it leaves the old browser in place.
    @discardableResult
    func makeDefaultBrowser() async -> Bool {
        refresh()
        guard !isDefaultBrowser, !isPromptingDefault else { return isDefaultBrowser }
        isPromptingDefault = true
        defer { isPromptingDefault = false }
        let app = Bundle.main.bundleURL
        do {
            // One confirmation covers http, https and HTML files; https is asked
            // for separately only if LaunchServices left it behind.
            try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http")
            if NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL != app.standardizedFileURL {
                try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https")
            }
        } catch {
            NSLog("Cra: default browser not changed: \(error.localizedDescription)")
        }
        refresh()
        return isDefaultBrowser
    }

    /// Gives web links back to `app` (the home page's Switch Back, after a week's try); macOS confirms as for Cra.
    @discardableResult
    func makeDefaultBrowser(_ app: URL) async -> Bool {
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http")
            if NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.standardizedFileURL != app.standardizedFileURL {
                try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https")
            }
        } catch {
            NSLog("Cra: default browser not given back: \(error.localizedDescription)")
        }
        refresh()
        return !isDefaultBrowser
    }

    /// Puts Cra's tile next to the current default browser's (Dia's DockClient
    /// order: beforeDefaultBrowser / afterDefaultBrowser) and restarts the Dock.
    @discardableResult
    func addToDock() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let apps = Dock.persistentApps()
        guard !Dock.contains(bundleID: id, in: apps) else { isInDock = true; return true }
        let updated = Dock.inserting(app: Bundle.main.bundleURL, bundleID: id, into: apps,
                                     after: defaultBrowserURL.flatMap { Bundle(url: $0)?.bundleIdentifier })
        guard Dock.write(updated) else { return false }
        isInDock = true
        return true
    }

    /// Returns an error message when macOS refused the change.
    @discardableResult
    func setLaunchAtLogin(_ on: Bool) -> String? {
        defer { refresh() }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if on && SMAppService.mainApp.status == .requiresApproval {
                return "Allow Cra in System Settings ▸ General ▸ Login Items."
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// The Dock's `persistent-apps` list (com.apple.dock), read and written the way
/// `defaults` does; the Dock only picks a change up when it restarts.
enum Dock {
    static let domain = "com.apple.dock" as CFString
    static let key = "persistent-apps" as CFString

    static func persistentApps() -> [[String: Any]] {
        CFPreferencesCopyAppValue(key, domain) as? [[String: Any]] ?? []
    }

    static func bundleID(of tile: [String: Any]) -> String? {
        (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
    }

    static func contains(bundleID id: String, in apps: [[String: Any]]) -> Bool {
        !id.isEmpty && apps.contains { bundleID(of: $0) == id }
    }

    /// The list with a tile for `app` after the tile of `neighbour`, or at the end.
    static func inserting(app: URL, bundleID id: String, into apps: [[String: Any]], after neighbour: String?) -> [[String: Any]] {
        let tile: [String: Any] = [
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": id,
                "file-label": FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: ""),
                "file-type": 41,
                "file-data": ["_CFURLString": app.absoluteString, "_CFURLStringType": 15] as [String: Any],
            ] as [String: Any],
        ]
        var out = apps
        let index = neighbour.flatMap { n in apps.firstIndex { bundleID(of: $0) == n } }.map { $0 + 1 } ?? apps.count
        out.insert(tile, at: index)
        return out
    }

    static func write(_ apps: [[String: Any]]) -> Bool {
        CFPreferencesSetAppValue(key, apps as CFArray, domain)
        guard CFPreferencesAppSynchronize(domain) else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        do { try p.run() } catch { return false }
        return true
    }
}
