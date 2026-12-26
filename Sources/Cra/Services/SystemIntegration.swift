import AppKit
import Observation
import ServiceManagement

/// Default browser and login item: what Dia's onboarding step (NewDefaultBrowserController: DefaultBrowserClient,
/// LaunchAtLoginClient) and Arc's "Set as Default Browser" menu item change, and whether the Dock keeps Cra. Dia's
/// DockClient, which rewrote the Dock's preferences and ran `killall Dock`, is left out: on macOS 26 the Dock didn't
/// always come back (#1962), and Arc never touches the Dock. See docs/arc-reverse-engineering.md, "Default browser".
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
        refreshDefaultBrowser()
        refreshSoon()
        // The default browser and login items can change in System Settings while Cra runs.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSoon() }
        }
    }

    /// How often each look ran since launch, for cra://debug?systemLooks (#1584), and how often the Dock's and the
    /// login item's ran on the main thread (systemLooksOnMain).
    @ObservationIgnored private(set) var looks = (browser: 0, dock: 0, loginItem: 0)
    @ObservationIgnored private(set) var looksOnMain = (dock: 0, loginItem: 0)

    /// Counts the looks made on the main thread, so one started off it before them doesn't bring back what was true then.
    @ObservationIgnored private var newest = (browser: 0, rest: 0)

    /// Every look at once, on the main thread, which can stand still for a second: only for the login item just changed,
    /// whose switch shows the answer. Anything else, the first look at launch included, is `refreshSoon`.
    private func refresh() {
        refreshDefaultBrowser()
        newest.rest += 1
        looks.dock += 1
        looksOnMain.dock += 1
        let docked = Dock.contains(bundleID: Bundle.main.bundleIdentifier ?? "", in: Dock.persistentApps())
        if isInDock != docked { isInDock = docked }
        looks.loginItem += 1
        looksOnMain.loginItem += 1
        let login = SMAppService.mainApp.status == .enabled
        if launchesAtLogin != login { launchesAtLogin = login }
    }

    /// The same looks at launch, for Cra coming forward and for a Settings page coming up, made off the main thread. The login
    /// item's status is a round trip to macOS's background task service (#1584), and made on every ⌘Tab back it held
    /// the main thread as Cra came to the front, where the windows wait for it (Discord, nyx: Cra took about a second
    /// to come forward). Settings froze the same way as it opened, 0.9 s for each page that asked.
    func refreshSoon() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let started = newest
        Task.detached(priority: .userInitiated) { [weak self] in
            let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            let handlerID = handler.flatMap { Bundle(url: $0)?.bundleIdentifier }
            let docked = Dock.contains(bundleID: id, in: Dock.persistentApps())
            let login = SMAppService.mainApp.status == .enabled
            await self?.took(handler: handler, isCra: handlerID == id, docked: docked, login: login, started: started)
        }
    }

    private func took(handler: URL?, isCra: Bool, docked: Bool, login: Bool, started: (browser: Int, rest: Int)) {
        looks.browser += 1
        looks.dock += 1
        looks.loginItem += 1
        if started.browser == newest.browser { setDefaultBrowser(handler, isCra: isCra) }
        guard started.rest == newest.rest else { return }
        if isInDock != docked { isInDock = docked }
        if launchesAtLogin != login { launchesAtLogin = login }
    }

    /// Only which app opens web links: what the Cra menu's Set as Default Browser row needs each time the menu opens.
    /// The menu ran the whole `refresh`, and the login item's status is a round trip to macOS's background task
    /// service, which can keep the main thread waiting: the Cra menu took about three seconds to open on a 2019
    /// MacBook Pro with macOS 15 (#1584).
    func refreshDefaultBrowser() {
        newest.browser += 1
        looks.browser += 1
        let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        setDefaultBrowser(handler, isCra: handler.flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier)
    }

    /// 司南（fork，12-26）：只核对默认浏览器，在后台——应用菜单每次开始跟踪时用。菜单里"设为默认浏览器"一行的校验
    /// 只读缓存（见 AppDelegate 的 validateMenuItem）：`urlForApplication(toOpen:)` 是 LaunchServices 的同步调用，在主线程上
    /// 几十到上百毫秒，正是"点了菜单过一会儿才出来"的那一段。核对完若结果变了，开着的应用菜单随即重校验。
    /// 司南（fork）：一轮菜单跟踪只自纠一次——10 秒内的再次跟踪直接跳过（连点菜单不叠加后台查询）。
    @ObservationIgnored private var lastDefaultBrowserRefresh = Date.distantPast
    func refreshDefaultBrowserSoon() {
        guard Date().timeIntervalSince(lastDefaultBrowserRefresh) > 10 else { return }
        lastDefaultBrowserRefresh = Date()
        let started = newest
        let id = Bundle.main.bundleIdentifier ?? ""
        Task.detached(priority: .utility) { [weak self] in
            let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            await self?.tookDefaultBrowser(handler: handler, isCra: handler.flatMap { Bundle(url: $0)?.bundleIdentifier } == id, started: started)
        }
    }

    private func tookDefaultBrowser(handler: URL?, isCra: Bool, started: (browser: Int, rest: Int)) {
        looks.browser += 1
        guard started.browser == newest.browser else { return }
        let was = isDefaultBrowser
        setDefaultBrowser(handler, isCra: isCra)
        if was != isDefaultBrowser { NSApp.mainMenu?.items.first?.submenu?.update() }
        // 场景等这一行再读数（后台自纠完成，计数稳定）。
        CraLog.note("default browser: background check done, \(isCra ? "Cra is default" : "another app is default")")
    }

    /// 司南（fork）：自上一次询问以来各查了几次，再把这里记为新起点（cra://debug?systemLooksSince=…，场景用）。
    @ObservationIgnored private var looksMark = (browser: 0, dock: 0, loginItem: 0)
    func looksSinceMark() -> (browser: Int, dock: Int, loginItem: Int) {
        let since = (browser: looks.browser - looksMark.browser, dock: looks.dock - looksMark.dock, loginItem: looks.loginItem - looksMark.loginItem)
        looksMark = looks
        return since
    }

    private func setDefaultBrowser(_ handler: URL?, isCra: Bool) {
        if isDefaultBrowser != isCra { isDefaultBrowser = isCra }
        let other = isCra ? nil : handler
        if defaultBrowserURL != other { defaultBrowserURL = other }
    }

    /// Asks macOS to make Cra the default browser; the system shows its own
    /// confirmation, and declining it leaves the old browser in place.
    @discardableResult
    func makeDefaultBrowser() async -> Bool {
        refreshDefaultBrowser()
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
        refreshDefaultBrowser()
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
        refreshDefaultBrowser()
        return !isDefaultBrowser
    }

    /// Returns an error message when macOS refused the change.
    @discardableResult
    func setLaunchAtLogin(_ on: Bool) -> String? {
        defer { refresh() }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if on && SMAppService.mainApp.status == .requiresApproval {
                return L10n.tr("Allow Cra in System Settings ▸ General ▸ Login Items.")
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// The Dock's `persistent-apps` list (com.apple.dock), read only (CraCore's DockTiles says why: #1962).
enum Dock {
    static func persistentApps() -> [[String: Any]] {
        CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
    }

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

    static func contains(bundleID id: String, in apps: [[String: Any]]) -> Bool {
        DockTiles.contains(bundleID: id, in: apps)
    }

    static func bundleID(of tile: [String: Any]) -> String? {
        (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
    }

    /// 司南（fork）：BundleMigration 迁移程序坞图标用——写回并重启 Dock（12-19 合并丢失，移植回）。
    /// 全工程唯一还写程序坞偏好的地方，只在 macOS 26 之前的一次性迁移里被调用（#1962，见 BundleMigration）。
    static func write(_ apps: [[String: Any]]) -> Bool {
        CFPreferencesSetAppValue("persistent-apps" as CFString, apps as CFArray, "com.apple.dock" as CFString)
        guard CFPreferencesAppSynchronize("com.apple.dock" as CFString) else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        do { try p.run() } catch { return false }
        return true
    }
}
