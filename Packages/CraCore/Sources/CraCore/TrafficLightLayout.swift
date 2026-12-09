import Foundation

/// Where the browser window's traffic lights go (issue #445). Arc moves the group to its taller
/// title row but keeps the system's spacing between the buttons: on macOS 26 its lights are 23 pt
/// apart from x 13 (AX frames 16 pt wide at 12/35/58, docs/arc-reverse-engineering.md), which is
/// AppKit's own pitch there. macOS 15 spaces them 20 pt apart, so a fixed pitch is wrong on one of
/// them: Cra's 24 pt left Sequoia's buttons 10 pt apart instead of 6.
public enum TrafficLightLayout {
    /// The close button's left edge in the browser window and the floating sidebar.
    public static let leading: Double = 13

    /// The buttons' left edges, given where AppKit put them (close, minimize, zoom, any that
    /// exist): the same gaps, shifted so the first starts at `leading`.
    public static func originsX(system: [Double], leading: Double = leading) -> [Double] {
        guard let first = system.first else { return [] }
        return system.map { leading + $0 - first }
    }

    /// The pitch AppKit gives an app linked on the SDK of the macOS it runs on: 23 pt from macOS 26 (the glass
    /// buttons), 20 pt before.
    public static func systemPitch(macOSMajor: Int) -> Double { macOSMajor >= 26 ? 23 : 20 }

    /// Whether the buttons AppKit drew are that macOS's own. AppKit picks them by the SDK a binary records: 0.1.59
    /// recorded SDK 14.0 (Xcode 27.2's `swift build`) and got macOS 14's flat buttons, 20 pt apart, on macOS 26
    /// (GitHub #876). `pitch` is the gap between the close and minimize buttons' left edges.
    public static func isCurrentLook(pitch: Double, macOSMajor: Int) -> Bool {
        abs(pitch - systemPitch(macOSMajor: macOSMajor)) < 0.5
    }

    /// Whether the window's own buttons are hidden. 司南（fork，2026-12-10）：语义翻转——系统
    /// Space 全屏（e3648a55）下 app 不再自绘全屏顶部条，"全屏把灯带回来"让 AppKit 的灰点
    /// 常驻页面左上（用户实测"三个小圆点问题依旧"）。现在：侧栏藏着灯就藏，全屏内外一致；
    /// 全屏悬停屏幕顶部时系统照常亮出菜单栏与灯，侧栏在外时灯随面板（骑手分支）。
    /// 退出全屏照旧随退出即走（GitHub #1175——现在由 sidebarHidden 一致覆盖）。
    /// - Parameters:
    ///   - sidebarHidden: the window's sidebar is hidden (it may be out over the page, with its own buttons).
    ///   - fullScreen: the window is full screen (its style mask says so).
    ///   - leavingFullScreen: AppKit announced the way out and hasn't finished it.
    public static func windowButtonsHidden(sidebarHidden: Bool, fullScreen: Bool, leavingFullScreen: Bool) -> Bool {
        sidebarHidden
    }

    /// Whether the window's buttons get their hidden state set now. A change of it does, and so does the end of a way
    /// into or out of full screen: AppKit then puts the title bar back where it belongs and can show the buttons in it
    /// again. Hidden as the exit started (#1175) and not set again once it had ended, they stayed in the window over the
    /// toolbar's buttons with the sidebar hidden (GitHub #1177).
    /// - Parameters:
    ///   - hidden: whether they should be hidden (`windowButtonsHidden`).
    ///   - applied: what was last set on them.
    ///   - fullScreenChanged: AppKit has just entered, left or failed to enter or leave full screen.
    public static func setsWindowButtons(hidden: Bool, applied: Bool, fullScreenChanged: Bool) -> Bool {
        hidden != applied || fullScreenChanged
    }

    /// What the floating sidebar's panel is to full screen. In a window it is full-screen capable, which is what gives
    /// its green button the full-screen arrows (#1107). Over a window in full screen it only rides along with it:
    /// full-screen capable there, it left the window unable to leave full screen once the sidebar had been out
    /// (GitHub #1175), and its buttons are hidden there anyway (#315).
    public enum PanelFullScreenRole: Equatable, Sendable { case primary, auxiliary }

    public static func floatingPanelRole(windowFullScreen: Bool) -> PanelFullScreenRole {
        windowFullScreen ? .auxiliary : .primary
    }
}
