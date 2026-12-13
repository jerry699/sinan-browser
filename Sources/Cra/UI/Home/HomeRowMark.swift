import AppKit

/// 司南（fork）：New Tab 行上图标位置的印章（CraCore HomePage.rowShowsMark），主页脚下默认浏览器条上的小图也是它。
/// 上游在这里画 Cra 的四段 C——单色模板图，随行的图标色着色（HomePage.rowMarkShades）；印章自带颜色，不是模板图。
enum HomeRowMark {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            guard let seal = Self.seal else { return false }
            // The picture carries Apple's grid margin round the tile, as the Dock's icons do (AppIconManager.gridBody):
            // only the tile is drawn.
            let edge = min(seal.size.width, seal.size.height), side = edge * AppIconManager.gridBody
            let margin = (edge - side) / 2
            seal.draw(in: rect, from: NSRect(x: margin, y: margin, width: side, height: side),
                      operation: .copy, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = L10n.tr("New Tab")
        return image
    }()

    /// 随包的印章图标；找不到时退回正在用的应用图标（印章换过的话就是换过的那个）。
    private static let seal = NSImage(named: "sinan-seal")
        ?? Bundle.main.url(forResource: "sinan-seal", withExtension: "png", subdirectory: "app-icons").flatMap(NSImage.init(contentsOf:))
        ?? NSApp.applicationIconImage
}
