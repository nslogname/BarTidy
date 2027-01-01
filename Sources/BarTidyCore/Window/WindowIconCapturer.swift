import AppKit
import ScreenCaptureKit

/// macOS 14–26：每个图标是一个窗口，逐个截取。
public struct WindowIconCapturer: IconCapturing {
    public init() {}

    public func capture(_ items: [MenuBarItemSnapshot]) async -> IconCaptureResult {
        var result = IconCaptureResult()
        do {
            let windows = Dictionary(try await ScreenCapture.windows().map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
            let scale = ScreenCapture.scale
            for item in items {
                guard let window = windows[item.windowID], window.frame.width > 1, window.frame.height > 1 else { continue }
                let key = item.identity.persistenceKey
                do {
                    let size = window.frame.size
                    let image = NSImage(cgImage: try await ScreenCapture.image(of: window, scale: scale, ignoresShadow: true), size: size)
                    result.icons[key] = CapturedMenuItemIcon(image: image, isLiveMenuBarCapture: true, logicalSize: size)
                } catch let error where !(error is Deadline.Exceeded) {
                    ScreenCapture.logger.error("Failed to capture \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        } catch {
            // 超时后不再截其余图标，否则会一个接一个地超时。
            result.hasTimedOut = error is Deadline.Exceeded
            ScreenCapture.logger.error("Failed to capture icons: \(error.localizedDescription, privacy: .public)")
        }
        return result
    }
}
