import AppKit

extension NSMenuItem {
    nonisolated(unsafe) private static var visibleImageKey: UInt8 = 0

    /// Space identifiers, layout previews and extension icons are part of the choice itself, even with decorative
    /// menu icons hidden (macOS 27).
    func setVisibleImage(_ image: NSImage?) {
        self.image = image
        objc_setAssociatedObject(self, &Self.visibleImageKey, image == nil ? nil : true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        if #available(macOS 27, *) {
            // 司南（fork）：SDK 15.5 里没有这个属性的类型——经 KVC 字符串键设值（运行时属性存在）
            setValue(image == nil ? true : NSNumber(value: true), forKey: "preferredImageVisibility")
        }
    }

    /// Whether the row asked for its picture to show where macOS 27 hides menu icons. Older macOS shows every
    /// picture, so there it reads the request itself, and a test there still sees a row that forgot to ask.
    var requestsVisibleImage: Bool {
        guard image != nil else { return false }
        if #available(macOS 27, *) {
            // 司南（fork）：SDK 15.5 无类型——关联对象是唯一在两代系统上都可靠的读取源
            return objc_getAssociatedObject(self, &Self.visibleImageKey) != nil
        }
        return objc_getAssociatedObject(self, &Self.visibleImageKey) != nil
    }
}
