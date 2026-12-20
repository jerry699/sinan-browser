import AppKit
import ServiceManagement

/// 2026-12-05 bundle id 迁移：`dk.kildahl.cra`（上游的身份，fork 一直沿用）→ `cn.sinanbrowser.sinan`。
/// 旧域的 defaults 一次性搬进新域；之后按迁移来的快照重挂系统身份（登录项 / 程序坞 / 默认浏览器）。
/// 浏览数据（历史、收藏、Chromium 各 profile、语义索引）都在数据文件夹里，按路径走，与 bundle id
/// 无关，不需要搬迁。旧 defaults 域保留不删，留作回滚；重装旧版也能接上。
@MainActor
enum BundleMigration {
    static let newID = "cn.sinanbrowser.sinan"
    static let oldID = "dk.kildahl.cra"
    private static let markerKey = "sinanBundleIDMigration2026-12"

    /// 在任何 defaults 读取者之前调用（applicationDidFinishLaunching 的第一行）。
    /// 测试副本（CRA_DATA_DIR）各用各的域，不做迁移。
    static func runIfNeeded() {
        guard Bundle.main.bundleIdentifier == newID,
              ProcessInfo.processInfo.environment["CRA_DATA_DIR"] == nil else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: markerKey) else { return }
        let old = defaults.persistentDomain(forName: oldID) ?? [:]
        if !old.isEmpty {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
            CraLog.note("bundle id migration: \(old.count) defaults copied from \(oldID)")
        }
        defaults.set(true, forKey: markerKey)
        // 身份重挂走系统调用（SMAppService / Dock 重启 / 系统确认框），异步做，不挡启动。
        // 快照在这里同步读掉——didBecomeActive 的后台刷新很快会用现值把它覆盖。
        let snapshot = defaults.dictionary(forKey: "SystemIntegration.snapshot") ?? [:]
        let login = snapshot["login"] as? Bool ?? false
        let dock = snapshot["dock"] as? Bool ?? false
        let wasDefault = snapshot["default"] as? Bool ?? false
        guard login || dock || wasDefault else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run { migrateIdentities(login: login, dock: dock, wasDefault: wasDefault) }
        }
    }

    private static func migrateIdentities(login: Bool, dock: Bool, wasDefault: Bool) {
        if login {
            // 重挂一条新 id 的登录项。旧 id 名下的条目不主动摘（这个 SDK 没有 label 构造器）：
            // 同一个可执行路径 + 应用自身的单实例逻辑，登录时不会双开；系统设置里可能残留
            // 一条旧名目的开关，无害。
            let message = SystemIntegration.shared.setLaunchAtLogin(true)
            CraLog.note("bundle id migration: login item re-registered (\(SystemIntegration.shared.launchesAtLogin))\(message.map { ": " + $0 } ?? "")")
        }
        // 上游 #1962：macOS 26 上 Dock 被 killall 后不会自己回来（launchd 只在不正常退出时才重启它），要
        // `launchctl kickstart` 才有程序坞。所以 26 起迁移不碰程序坞——旧图块留在原地（路径已失效，点不开，
        // 拖出去即可），司南要放回程序坞得手动拖；登录项和默认浏览器两项不受影响。
        if dock && ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 {
            let id = Bundle.main.bundleIdentifier ?? newID
            let apps = Dock.persistentApps()
            let hadOld = Dock.contains(bundleID: oldID, in: apps)
            let hasNew = Dock.contains(bundleID: id, in: apps)
            if hadOld || !hasNew {
                // 一次写完：旧图块滤掉、新图块插回默认浏览器旁边，Dock 只重启一回。
                let updated = Dock.inserting(app: Bundle.main.bundleURL, bundleID: id,
                                             into: apps.filter { Dock.bundleID(of: $0) != oldID },
                                             after: SystemIntegration.shared.defaultBrowserURL.flatMap { Bundle(url: $0)?.bundleIdentifier })
                _ = Dock.write(updated)
                CraLog.note("bundle id migration: dock tile swapped (had old tile: \(hadOld))")
            }
        }
        if wasDefault {
            // makeDefaultBrowser 先刷新（新 id 在 LaunchServices 里已不是默认），再请系统弹一次确认。
            CraLog.note("bundle id migration: asking macOS to re-claim default browser")
            Task { @MainActor in _ = await SystemIntegration.shared.makeDefaultBrowser() }
        }
    }
}
