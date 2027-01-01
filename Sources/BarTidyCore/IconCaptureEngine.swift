import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit
import os

/// Represents an icon image ready for display in the Layout Manager strip or Popup Bar.
public struct CapturedMenuItemIcon {
    public let image: NSImage
    /// True when captured live from the macOS menu bar window (render at natural aspect ratio).
    /// False when falling back to an app icon or SF Symbol (render as square badge).
    public let isLiveMenuBarCapture: Bool
    /// Natural logical size in points.
    public let logicalSize: NSSize

    public init(image: NSImage, isLiveMenuBarCapture: Bool, logicalSize: NSSize) {
        self.image = image
        self.isLiveMenuBarCapture = isLiveMenuBarCapture
        self.logicalSize = logicalSize
    }
}

/// Captures crisp, transparent-background Retina snapshots of menu bar status items using
/// ScreenCaptureKit (`SCScreenshotManager`) with `CGWindowListCreateImage` fallback,
/// gracefully degrading to app icons / SF Symbols when Screen Recording permission is not granted.
@MainActor
public final class IconCaptureEngine {
    /// Alpha (0-255) a pixel needs to count as drawn; menu bar glyph edges are well above this.
    private nonisolated static let visibleAlphaThreshold: UInt8 = 24

    /// The hosted menu bar window is a single full-width strip; anything narrower or taller is not it.
    private static let hostedBarMinWidth: CGFloat = 200

    private static let hostedBarMaxHeight: CGFloat = 64

    /// Empty space macOS leaves on each side of a status item's drawing.
    private nonisolated static let iconMargin: CGFloat = 7

    /// macOS 27+: pause between two captures of the menu bar that are compared, and how often to compare at most, as a
    /// clock or an animated icon may never stand still.
    private static let stillCheckInterval: UInt64 = 60_000_000

    private static let stillCheckCount = 8

    /// The macOS capture service sometimes never answers. Callers block layout changes while they wait for icons.
    private static let captureTimeout: TimeInterval = 3

    private static let logger = Logger(subsystem: "BarTidy", category: "IconCaptureEngine")

    /// macOS returned an image that could not be copied.
    private struct CopyFailed: Error {}

    private var cache: [String: CapturedMenuItemIcon] = [:]

    /// Whether macOS did not answer in time during the latest `captureIcons`.
    public private(set) var hasTimedOut = false

    /// Captures persisted per item identity (frames are not part of the key, so moves keep them). Items that
    /// stay concealed, e.g. in the macOS 27 « overflow where nothing can be captured, keep their real glyph
    /// across relaunches instead of dropping to an app icon. Nil disables persistence.
    private let diskCacheDirectory: URL?

    public nonisolated static var defaultDiskCacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("BarTidy/MenuBarIcons", isDirectory: true)
    }

    public init(diskCacheDirectory: URL? = IconCaptureEngine.defaultDiskCacheDirectory) {
        self.diskCacheDirectory = diskCacheDirectory
    }

    /// Latest capture of an item from memory, else from the disk cache.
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

    /// Returns a dedicated SF Symbol (for Control Center sub-items) or the owning app's icon as fallback.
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

    /// Captures live transparent menu bar images for the provided items.
    public func captureIcons(for items: [MenuBarItemSnapshot]) async -> [String: CapturedMenuItemIcon] {
        var result: [String: CapturedMenuItemIcon] = [:]
        hasTimedOut = false
        guard !items.isEmpty else { return result }

        guard PermissionManager.currentStatus().screenRecordingGranted else {
            for item in items {
                result[item.identity.persistenceKey] = cachedIcon(for: item) ?? fallbackIcon(for: item)
            }
            return result
        }

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        var scWindowsByID: [CGWindowID: SCWindow] = [:]
        var hostedBar: (image: CGImage, frame: CGRect)?

        do {
            let shareable = try await Deadline.run(seconds: Self.captureTimeout) {
                try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            }
            scWindowsByID = Dictionary(
                shareable.windows.map { ($0.windowID, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            if items.contains(where: { HostedMenuBarReader.isSynthetic($0.windowID) }) {
                hostedBar = await captureHostedBar(from: shareable, scale: scale)
            }
        } catch {
            hasTimedOut = error is Deadline.Exceeded
            Self.logger.error("Failed to list windows: \(error.localizedDescription, privacy: .public)")
        }

        let hostedLayout = hostedBar == nil ? nil : HostedMenuBarReader.readBarLayout()

        for item in items {
            let key = item.identity.persistenceKey

            // Primary path: macOS 14+ ScreenCaptureKit transparent window capture
            if let scWindow = scWindowsByID[item.windowID],
               scWindow.frame.width > 1,
               scWindow.frame.height > 1 {
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let config = SCStreamConfiguration()
                config.width = max(1, Int((scWindow.frame.width * scale).rounded()))
                config.height = max(1, Int((scWindow.frame.height * scale).rounded()))
                config.scalesToFit = false
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                config.backgroundColor = .clear

                do {
                    let cgImage = try await Self.captureImage(filter: filter, configuration: config)
                    let size = NSSize(width: scWindow.frame.width, height: scWindow.frame.height)
                    let nsImage = NSImage(cgImage: cgImage, size: size)
                    let captured = CapturedMenuItemIcon(
                        image: nsImage,
                        isLiveMenuBarCapture: true,
                        logicalSize: size
                    )
                    store(captured, for: key)
                    result[key] = captured
                    continue
                } catch is Deadline.Exceeded {
                    // The other windows would only time out one after another.
                    hasTimedOut = true
                    Self.logger.error("Capture of \(key, privacy: .public) timed out")
                    scWindowsByID = [:]
                } catch {
                    Self.logger.error("Failed to capture \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }

            // macOS 27+: icons live inside MenuBarAgent's single menu bar window, so crop them from one capture.
            if let hostedBar, let hostedLayout, !item.isOffscreen,
               let area = Self.cropFrame(for: item, layout: hostedLayout),
               let captured = Self.crop(area, from: hostedBar.image, barFrame: hostedBar.frame, scale: scale) {
                store(captured, for: key)
                result[key] = captured
                continue
            }

            result[key] = cachedIcon(for: item) ?? fallbackIcon(for: item)
        }

        return result
    }

    /// Keeps a fresh capture in memory and on disk.
    /// - Parameters:
    ///   - icon: Live capture.
    ///   - key: Item `persistenceKey`.
    private func store(_ icon: CapturedMenuItemIcon, for key: String) {
        cache[key] = icon
        guard let url = diskURL(for: key),
              let cgImage = icon.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        // PNG keeps the logical size via its DPI, so Retina captures load back at their point size.
        rep.size = icon.logicalSize
        guard let data = rep.representation(using: .png, properties: [:]) else {
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            Self.logger.error("Failed to cache icon for \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// File of an item in the disk cache; the key is percent-encoded so it is always a single safe file name.
    /// - Parameter key: Item `persistenceKey`.
    /// - Returns: The file URL, or nil when persistence is disabled.
    private func diskURL(for key: String) -> URL? {
        guard let diskCacheDirectory,
              let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            return nil
        }
        return diskCacheDirectory.appendingPathComponent(name + ".png", isDirectory: false)
    }

    /// Picks the crop area of a hosted item. MenuBarAgent's own extras report exact frames, while third-party
    /// frames bleed 1pt into each neighbor, so those use the MenuBarAgent slot underneath them instead.
    /// Any Live Activity pill painting into the area is cut off.
    /// - Parameters:
    ///   - item: Visible hosted item.
    ///   - layout: Bar layout from `HostedMenuBarReader.readBarLayout()`.
    /// - Returns: The area to crop, falling back to the item frame when no slot matches. Nil when a pill covers more than
    ///   the icon's margin: on a full menu bar macOS draws pills over icons.
    public nonisolated static func cropFrame(for item: MenuBarItemSnapshot, layout: HostedMenuBarReader.BarLayout) -> CGRect? {
        var area = item.frame
        if item.bundleIdentifier != HostedMenuBarReader.menuBarAgentBundleID,
           let slot = HostedMenuBarReader.slot(ofIconAt: item.frame, in: layout.slots) {
            area = slot
        }
        let fullWidth = area.width
        for pill in layout.liveActivities where pill.maxX > area.minX && pill.minX < area.maxX {
            if pill.midX < area.midX {
                area = CGRect(x: pill.maxX, y: area.minY, width: area.maxX - pill.maxX, height: area.height)
            } else {
                area = CGRect(x: area.minX, y: area.minY, width: pill.minX - area.minX, height: area.height)
            }
        }
        guard fullWidth - area.width <= iconMargin else { return nil }
        return area
    }

    /// Captures MenuBarAgent's full-width menu bar window (macOS 27+) once per preview refresh.
    /// - Parameters:
    ///   - shareable: Current shareable content.
    ///   - scale: Backing scale factor.
    /// - Returns: The bar image and its frame in global CoreGraphics coordinates, or nil if unavailable.
    private func captureHostedBar(from shareable: SCShareableContent, scale: CGFloat) async -> (image: CGImage, frame: CGRect)? {
        guard let bar = shareable.windows.first(where: { window in
            window.owningApplication?.bundleIdentifier == HostedMenuBarReader.menuBarAgentBundleID
                && window.frame.width >= Self.hostedBarMinWidth
                && window.frame.height <= Self.hostedBarMaxHeight
        }) else {
            return nil
        }
        let config = SCStreamConfiguration()
        config.width = max(1, Int((bar.frame.width * scale).rounded()))
        config.height = max(1, Int((bar.frame.height * scale).rounded()))
        config.scalesToFit = false
        config.showsCursor = false
        config.backgroundColor = .clear
        do {
            // Icons report their final frames while they still slide, so only a picture that no longer changes fits them.
            var image = try await Self.captureImage(filter: SCContentFilter(desktopIndependentWindow: bar), configuration: config)
            for _ in 0..<Self.stillCheckCount {
                try? await Task.sleep(nanoseconds: Self.stillCheckInterval)
                let next = try await Self.captureImage(filter: SCContentFilter(desktopIndependentWindow: bar), configuration: config)
                let isStill = next.dataProvider?.data == image.dataProvider?.data
                image = next
                if isStill { break }
            }
            return (image, bar.frame)
        } catch {
            hasTimedOut = error is Deadline.Exceeded
            Self.logger.error("Failed to capture the menu bar: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Takes one screenshot and copies it right away, because icons stay cached long after the capture.
    /// - Parameters:
    ///   - filter: Window to capture.
    ///   - configuration: Capture settings.
    /// - Returns: An image that is safe to keep.
    /// - Throws: `Deadline.Exceeded` when macOS does not answer in time, `CopyFailed`, or the capture error.
    private static func captureImage(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws -> CGImage {
        try await Deadline.run(seconds: captureTimeout) {
            let shared = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            guard let owned = ownedCopy(of: shared) else {
                throw CopyFailed()
            }
            return owned
        }
    }

    /// Redraws an image into memory BarTidy owns. ScreenCaptureKit may hand out a buffer that macOS reuses later;
    /// drawing it after that can crash.
    /// - Parameter image: Image to copy.
    /// - Returns: The copy, or nil when the image cannot be drawn. Never use the original instead.
    nonisolated public static func ownedCopy(of image: CGImage) -> CGImage? {
        // Keeps the source colors; sRGB covers color spaces an 8-bit RGBA bitmap does not support.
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

    /// True when at least one pixel of `image` is noticeably opaque.
    /// - Parameter image: Image to inspect, typically a small menu bar crop.
    /// - Returns: False for a fully (or almost fully) transparent image.
    nonisolated public static func hasVisiblePixels(_ image: CGImage) -> Bool {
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

    /// Crops one status item out of the hosted menu bar capture. The crop spans the full bar height, like the
    /// legacy per-item window captures, so the views' size-to-height scaling renders it at the usual size.
    /// - Parameters:
    ///   - itemFrame: Item frame in global CoreGraphics coordinates.
    ///   - image: Capture of the whole bar.
    ///   - barFrame: Frame of the bar window in global CoreGraphics coordinates.
    ///   - scale: Backing scale factor of the capture.
    /// - Returns: The item's icon, or nil when the frame falls outside the capture.
    private static func crop(_ itemFrame: CGRect, from image: CGImage, barFrame: CGRect, scale: CGFloat) -> CapturedMenuItemIcon? {
        let pixelRect = CGRect(
            x: (itemFrame.minX - barFrame.minX) * scale,
            y: 0,
            width: itemFrame.width * scale,
            height: barFrame.height * scale
        ).integral
        // A folded or not-yet-drawn item leaves an empty area; caching that would blank its icon everywhere.
        guard CGRect(x: 0, y: 0, width: image.width, height: image.height).contains(pixelRect),
              let cropped = image.cropping(to: pixelRect),
              hasVisiblePixels(cropped) else {
            return nil
        }
        let size = NSSize(width: itemFrame.width, height: barFrame.height)
        return CapturedMenuItemIcon(image: NSImage(cgImage: cropped, size: size), isLiveMenuBarCapture: true, logicalSize: size)
    }
}
