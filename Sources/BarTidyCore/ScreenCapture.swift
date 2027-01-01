import AppKit
import CoreGraphics
import ScreenCaptureKit
import os

/// 截取单个窗口。两种截图方式共用。
@MainActor
public enum ScreenCapture {
    /// 截图返回的图像无法复制。
    private struct CopyFailed: Error {}

    /// 系统的截图服务有时一直不回应，而等图标时布局操作都被挡着。
    private static let timeout: TimeInterval = 3
    /// 像素的不透明度（0–255）超过它才算画了东西。
    private nonisolated static let visibleAlphaThreshold: UInt8 = 24

    static let logger = Logger(subsystem: "BarTidy", category: "IconCapture")

    static var scale: CGFloat { NSScreen.main?.backingScaleFactor ?? 2 }

    static func windows() async throws -> [SCWindow] {
        try await Deadline.run(seconds: timeout) {
            try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }.windows
    }

    /// - Parameter scale: 一次截图只读一次 `scale`；主屏幕中途变化时，前后读到的可能不同。
    /// - Throws: 超时抛 `Deadline.Exceeded`。
    static func image(of window: SCWindow, scale: CGFloat, ignoresShadow: Bool = false) async throws -> CGImage {
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((window.frame.width * scale).rounded()))
        configuration.height = max(1, Int((window.frame.height * scale).rounded()))
        configuration.scalesToFit = false
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = ignoresShadow
        configuration.backgroundColor = .clear
        return try await Deadline.run(seconds: timeout) {
            let shared = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration
            )
            guard let owned = ownedCopy(of: shared) else { throw CopyFailed() }
            return owned
        }
    }

    /// 把图像画进 BarTidy 自己的内存。系统之后可能复用原来的缓冲区，那时再画会崩溃。
    /// - Returns: 画不了时为 nil，不能改用原图。
    public nonisolated static func ownedCopy(of image: CGImage) -> CGImage? {
        // 优先保留原色彩空间，8 位 RGBA 不支持的改用 sRGB。
        let colorSpaces = [image.colorSpace, CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
        for colorSpace in colorSpaces {
            guard let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                continue
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context.makeImage()
        }
        return nil
    }

    /// 是否至少有一个看得见的像素。
    public nonisolated static func hasVisiblePixels(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else {
            return false
        }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for offset in stride(from: 3, to: width * height * 4, by: 4) where pixels[offset] > visibleAlphaThreshold {
            return true
        }
        return false
    }
}
