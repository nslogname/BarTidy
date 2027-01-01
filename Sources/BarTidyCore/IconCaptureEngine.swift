import AppKit
import CoreGraphics

/// 布局管理器和 Popup Bar 里显示的图标。
public struct CapturedMenuItemIcon {
    public let image: NSImage
    /// 是否从菜单栏截取。是则按原比例显示，否则是应用图标或 SF Symbol，按方形显示。
    public let isLiveMenuBarCapture: Bool
    /// 原始大小，单位是点。
    public let logicalSize: NSSize

    public init(image: NSImage, isLiveMenuBarCapture: Bool, logicalSize: NSSize) {
        self.image = image
        self.isLiveMenuBarCapture = isLiveMenuBarCapture
        self.logicalSize = logicalSize
    }
}

/// 从菜单栏截取图标的方式，两种菜单栏各有一种。
@MainActor
public protocol IconCapturing {
    /// 截取给定的图标，截不到的不放进结果。
    func capture(_ items: [MenuBarItemSnapshot]) async -> IconCaptureResult
}

public struct IconCaptureResult {
    /// 按图标的 `persistenceKey`。
    public var icons: [String: CapturedMenuItemIcon] = [:]
    /// 系统截图服务没有及时回应。
    public var hasTimedOut = false
}

/// 提供图标图片：先截图，截不到用缓存，再不行用应用图标。
@MainActor
public final class IconCaptureEngine {
    private let capturer: any IconCapturing
    private var cache: [String: CapturedMenuItemIcon] = [:]
    /// 截图按图标身份存盘，所以移动后仍然有效。一直折叠着截不到的图标，重启后也能显示原样。为 nil 时不存盘。
    private let diskCacheDirectory: URL?

    /// 最近一次截图时系统是否没有及时回应。
    public private(set) var hasTimedOut = false

    public nonisolated static var defaultDiskCacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("BarTidy/MenuBarIcons", isDirectory: true)
    }

    public init(capturer: any IconCapturing, diskCacheDirectory: URL? = IconCaptureEngine.defaultDiskCacheDirectory) {
        self.capturer = capturer
        self.diskCacheDirectory = diskCacheDirectory
    }

    /// 最近一次截到的图标，先找内存再找磁盘。
    public func cachedIcon(for item: MenuBarItemSnapshot) -> CapturedMenuItemIcon? {
        let key = item.identity.persistenceKey
        if let icon = cache[key] {
            return icon
        }
        guard let url = diskURL(for: key), let image = NSImage(contentsOf: url), image.size.width > 0 else {
            return nil
        }
        let icon = CapturedMenuItemIcon(image: image, isLiveMenuBarCapture: true, logicalSize: image.size)
        cache[key] = icon
        return icon
    }

    public func clearCache() {
        cache.removeAll()
    }

    /// 截不到时的替代：系统图标用 SF Symbol，其他用应用图标。
    public func fallbackIcon(for item: MenuBarItemSnapshot) -> CapturedMenuItemIcon {
        if let symbol = item.fallbackSymbolName,
           let img = NSImage(systemSymbolName: symbol, accessibilityDescription: item.displayName) {
            img.isTemplate = true
            return CapturedMenuItemIcon(
                image: img,
                isLiveMenuBarCapture: false,
                logicalSize: NSSize(width: 20, height: 20)
            )
        }
        if let app = NSRunningApplication(processIdentifier: item.pid), let icon = app.icon {
            return CapturedMenuItemIcon(
                image: icon,
                isLiveMenuBarCapture: false,
                logicalSize: NSSize(width: 22, height: 22)
            )
        }
        let placeholder = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName)
            ?? NSImage()
        placeholder.isTemplate = true
        return CapturedMenuItemIcon(
            image: placeholder,
            isLiveMenuBarCapture: false,
            logicalSize: NSSize(width: 20, height: 20)
        )
    }

    /// 每个图标都会有结果。没有屏幕录制权限时不截图。
    public func captureIcons(for items: [MenuBarItemSnapshot]) async -> [String: CapturedMenuItemIcon] {
        hasTimedOut = false
        guard !items.isEmpty else { return [:] }
        var icons: [String: CapturedMenuItemIcon] = [:]
        if PermissionManager.currentStatus().screenRecordingGranted {
            let captured = await capturer.capture(items)
            hasTimedOut = captured.hasTimedOut
            captured.icons.forEach { store($0.value, for: $0.key) }
            icons = captured.icons
        }
        for item in items where icons[item.identity.persistenceKey] == nil {
            icons[item.identity.persistenceKey] = cachedIcon(for: item) ?? fallbackIcon(for: item)
        }
        return icons
    }

    private func store(_ icon: CapturedMenuItemIcon, for key: String) {
        cache[key] = icon
        guard let url = diskURL(for: key),
              let cgImage = icon.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        // PNG 用 DPI 记住点尺寸，Retina 截图读回来大小不变。
        rep.size = icon.logicalSize
        guard let data = rep.representation(using: .png, properties: [:]) else {
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            ScreenCapture.logger.error("Failed to cache icon for \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 键经过百分号编码，保证是一个合法的文件名。
    private func diskURL(for key: String) -> URL? {
        guard let diskCacheDirectory,
              let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            return nil
        }
        return diskCacheDirectory.appendingPathComponent(name + ".png", isDirectory: false)
    }
}
