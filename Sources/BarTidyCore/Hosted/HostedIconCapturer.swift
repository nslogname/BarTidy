import AppKit
import ScreenCaptureKit

/// macOS 27：所有图标画在 MenuBarAgent 的一个窗口里，截一次再逐个裁剪。
///
/// 截取菜单栏可能吞掉它的下一次点击，所以用户正在点菜单栏时不要调用。
public struct HostedIconCapturer: IconCapturing {
    /// 菜单栏窗口横跨整个屏幕，太窄或太高的都不是。
    private static let barMinWidth: CGFloat = 200
    private static let barMaxHeight: CGFloat = 64
    /// 系统在图标两侧留的空白。
    private nonisolated static let iconMargin: CGFloat = 7
    /// 两次对比截图的间隔和次数上限；时钟或动画图标可能一直在变。
    private static let stillCheckInterval: UInt64 = 60_000_000
    private static let stillCheckCount = 8

    public init() {}

    public func capture(_ items: [MenuBarItemSnapshot]) async -> IconCaptureResult {
        var result = IconCaptureResult()
        do {
            guard let bar = try await ScreenCapture.windows().first(where: Self.isMenuBar) else { return result }
            let scale = ScreenCapture.scale
            let image = try await Self.stillImage(of: bar, scale: scale)
            let layout = HostedMenuBarReader.readBarLayout()
            for item in items where !item.isOffscreen {
                guard let area = Self.cropFrame(for: item, layout: layout) else { continue }
                result.icons[item.identity.persistenceKey] = Self.crop(area, from: image, barFrame: bar.frame, scale: scale)
            }
        } catch {
            result.hasTimedOut = error is Deadline.Exceeded
            ScreenCapture.logger.error("Failed to capture the menu bar: \(error.localizedDescription, privacy: .public)")
        }
        return result
    }

    /// 图标的裁剪范围：第三方图标以格子为准，并切掉实时活动胶囊盖住的部分。
    /// - Returns: 胶囊盖住的超过图标的空白时为 nil；菜单栏很满时系统会把胶囊画在图标上。
    public nonisolated static func cropFrame(for item: MenuBarItemSnapshot, layout: HostedMenuBarReader.BarLayout) -> CGRect? {
        var area = item.frame
        if item.bundleIdentifier != HostedMenuBarReader.menuBarAgentBundleID,
           let slot = HostedMenuBarReader.slot(ofIconAt: item.frame, in: layout.slots) {
            area = slot
        }
        let fullWidth = area.width
        for pill in layout.liveActivities where pill.maxX > area.minX && pill.minX < area.maxX {
            // 胶囊可能比图标宽得多，两侧都超出去。宽度不能为负，否则 `CGRect.width` 会返回它的绝对值。
            if pill.midX < area.midX {
                area = CGRect(x: pill.maxX, y: area.minY, width: max(0, area.maxX - pill.maxX), height: area.height)
            } else {
                area = CGRect(x: area.minX, y: area.minY, width: max(0, pill.minX - area.minX), height: area.height)
            }
        }
        guard fullWidth - area.width <= iconMargin else { return nil }
        return area
    }

    private static func isMenuBar(_ window: SCWindow) -> Bool {
        window.owningApplication?.bundleIdentifier == HostedMenuBarReader.menuBarAgentBundleID
            && window.frame.width >= barMinWidth && window.frame.height <= barMaxHeight
    }

    /// 图标滑动时已经报告最终位置，所以要等画面不再变化，位置和图像才对得上。
    private static func stillImage(of bar: SCWindow, scale: CGFloat) async throws -> CGImage {
        var image = try await ScreenCapture.image(of: bar, scale: scale)
        for _ in 0..<stillCheckCount {
            try? await Task.sleep(nanoseconds: stillCheckInterval)
            let next = try await ScreenCapture.image(of: bar, scale: scale)
            let isStill = next.dataProvider?.data == image.dataProvider?.data
            image = next
            if isStill { break }
        }
        return image
    }

    /// 裁出整个菜单栏高度，和 14–26 的单窗口截图一样高，显示时大小一致。
    /// - Returns: 超出截图或是空白时为 nil；空白的图存进缓存会让图标到处都不显示。
    private static func crop(_ itemFrame: CGRect, from image: CGImage, barFrame: CGRect, scale: CGFloat) -> CapturedMenuItemIcon? {
        let pixelRect = CGRect(
            x: (itemFrame.minX - barFrame.minX) * scale,
            y: 0,
            width: itemFrame.width * scale,
            height: barFrame.height * scale
        ).integral
        guard CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(pixelRect),
              let cropped = image.cropping(to: pixelRect), ScreenCapture.hasVisiblePixels(cropped) else {
            return nil
        }
        let size = NSSize(width: itemFrame.width, height: barFrame.height)
        return CapturedMenuItemIcon(image: NSImage(cgImage: cropped, size: size), isLiveMenuBarCapture: true, logicalSize: size)
    }
}
