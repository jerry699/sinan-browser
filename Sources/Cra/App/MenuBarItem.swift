import AppKit

/// The menu bar item of Settings ▸ Advanced ▸ "Keep Cra in the menu bar" (GitHub #231). Arc has
/// none, so it is a plain macOS status item: Cra's C mark as a template image, and a menu that
/// AppDelegate builds each time it opens (the shortcuts follow Settings ▸ Shortcuts).
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let build: (NSMenu) -> Void

    init(build: @escaping (NSMenu) -> Void) {
        self.build = build
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.image = Self.icon
        item.button?.setAccessibilityLabel(L10n.tr("Cra"))
        item.button?.toolTip = L10n.tr("Cra")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        build(menu)
    }

    /// 司南（fork）：菜单栏用随包的印章（resources/app-icons/sinan-seal.png），和 Dock 的默认图标是同一张图，
    /// 自带颜色、不随菜单栏明暗反转；包里没有它时退回上游的 C 弧。
    /// resources/brand/cra-mark-mono: one arc of radius 18 and width 19 on a 64-point square,
    /// open to the right between ±52°, with round ends. 16 pt, like the system's own items.
    static let icon: NSImage = {
        let side: CGFloat = 16
        let seal = NSImage(named: "sinan-seal")
            ?? Bundle.main.url(forResource: "sinan-seal", withExtension: "png", subdirectory: "app-icons").flatMap(NSImage.init(contentsOf:))
        if let seal {
            seal.size = NSSize(width: side, height: side)
            seal.isTemplate = false
            return seal
        }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let scale = rect.height / 55  // the ink is 55 tall and 48 wide, its middle 3.5 left of the arc's centre
            let path = NSBezierPath()
            path.appendArc(withCenter: NSPoint(x: rect.midX + 3.5 * scale, y: rect.midY), radius: 18 * scale,
                           startAngle: 52, endAngle: 308)
            path.lineWidth = 19 * scale
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
