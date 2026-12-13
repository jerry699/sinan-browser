import AppKit

extension NSMenuItem {
    /// Space identifiers and layout previews are part of the choice itself, even with decorative menu icons hidden.
    /// 司南（fork）：`NSMenuItem.preferredImageVisibility` 是 macOS 27 的接口，本机和 fork 的 CI 用的 SDK
    /// （CLT 16.4 / macOS 15.5）里没有它的声明，写在 `#available` 里也引用不到。这里退回 macOS 27 之前的行为：
    /// 图片设了就显示。macOS 27 起由系统按它对未声明应用的默认方式处理。
    func setVisibleImage(_ image: NSImage?) {
        self.image = image
    }

    var requestsVisibleImage: Bool {
        image != nil
    }
}
