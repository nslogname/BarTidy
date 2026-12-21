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

    private static let logger = Logger(subsystem: "BarTidy", category: "IconCaptureEngine")

    private var cache: [String: CapturedMenuItemIcon] = [:]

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
        guard !items.isEmpty else { return result }

        guard PermissionManager.currentStatus().screenRecordingGranted else {
            for item in items {
                result[item.identity.persistenceKey] = cachedIcon(for: item) ?? fallbackIcon(for: item)
            }
            return result
        }

        let live = await captureHostedOrWindowIcons(for: items, allowOffscreenHostedSlots: false)
        for item in items {
            let key = item.identity.persistenceKey
            if let captured = live[key] {
                result[key] = captured
            } else {
                result[key] = cachedIcon(for: item) ?? fallbackIcon(for: item)
            }
        }
        return result
    }

    /// Fresh menu bar glyphs only. Hidden hosted items are cropped from MenuBarAgent's own bar window,
    /// which still paints them after the collapsed spacer conceals them on screen.
    /// Cache and app-icon fallbacks are omitted so a watch comparison never treats an old picture as live.
    public func captureLiveIcons(for items: [MenuBarItemSnapshot]) async -> [String: CapturedMenuItemIcon] {
        await captureHostedOrWindowIcons(for: items, allowOffscreenHostedSlots: true)
    }

    /// Captures live icons from per-item windows or from MenuBarAgent's hosted bars.
    /// - Parameters:
    ///   - items: Items to capture.
    ///   - allowOffscreenHostedSlots: When true, folded items are resolved through MenuBarAgent slots by pid.
    /// - Returns: Live captures keyed by `persistenceKey`. Missing items are omitted.
    private func captureHostedOrWindowIcons(
        for items: [MenuBarItemSnapshot],
        allowOffscreenHostedSlots: Bool
    ) async -> [String: CapturedMenuItemIcon] {
        var result: [String: CapturedMenuItemIcon] = [:]
        guard !items.isEmpty else { return result }

        guard PermissionManager.currentStatus().screenRecordingGranted else {
            return result
        }

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        var scWindowsByID: [CGWindowID: SCWindow] = [:]
        var hostedBars: [(image: CGImage, frame: CGRect)] = []

        if let shareable = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) {
            scWindowsByID = Dictionary(
                shareable.windows.map { ($0.windowID, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            if items.contains(where: { HostedMenuBarReader.isSynthetic($0.windowID) }) {
                hostedBars = await captureHostedBars(from: shareable, scale: scale)
            }
        }

        let hostedLayout = hostedBars.isEmpty ? nil : HostedMenuBarReader.readBarLayout()
        let hostedSlots = (allowOffscreenHostedSlots && !hostedBars.isEmpty) ? HostedMenuBarReader.readHostedSlots() : []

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

                if let cgImage = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                ),
                   // Copy out of ScreenCaptureKit's buffer before keeping the image across awaits.
                   // A failed copy must not fall back to the shared image: macOS recycles that
                   // buffer later and any redraw then crashes the process (freed data provider).
                   let owned = IconImageComparator.ownedBitmapCopy(cgImage) {
                    let size = NSSize(width: scWindow.frame.width, height: scWindow.frame.height)
                    let nsImage = NSImage(cgImage: owned, size: size)
                    let captured = CapturedMenuItemIcon(
                        image: nsImage,
                        isLiveMenuBarCapture: true,
                        logicalSize: size
                    )
                    store(captured, for: key)
                    result[key] = captured
                    continue
                }
            }

            // macOS 27+: icons live inside MenuBarAgent's menu bar windows, so crop them from the matching display.
            if let hostedLayout,
               let captured = cropHostedItem(
                item,
                bars: hostedBars,
                layout: hostedLayout,
                slots: hostedSlots,
                allowOffscreenHostedSlots: allowOffscreenHostedSlots,
                scale: scale
               ) {
                store(captured, for: key)
                result[key] = captured
            }
        }

        return result
    }

    /// Crops one hosted item from the menu bar window that actually contains it.
    private func cropHostedItem(
        _ item: MenuBarItemSnapshot,
        bars: [(image: CGImage, frame: CGRect)],
        layout: HostedMenuBarReader.BarLayout,
        slots: [HostedMenuBarReader.HostedSlot],
        allowOffscreenHostedSlots: Bool,
        scale: CGFloat
    ) -> CapturedMenuItemIcon? {
        var candidates: [(frame: CGRect, barFrame: CGRect?)] = []
        if !item.isOffscreen {
            candidates.append((Self.cropFrame(for: item, layout: layout), nil))
        }
        if allowOffscreenHostedSlots {
            for resolved in HostedMenuBarReader.frames(forPID: item.pid, itemIndex: item.processItemIndex, slots: slots) {
                candidates.append((resolved.frame, resolved.barFrame))
            }
        }
        for candidate in candidates {
            let matchingBars = bars.filter { bar in
                if let barFrame = candidate.barFrame {
                    return DisplayGeometry.barsMatch(bar.frame, barFrame)
                }
                return DisplayGeometry.itemBelongs(to: bar.frame, item: candidate.frame)
            }
            // Never fall back to every bar: two displays can share a width, and cropping the wrong
            // strip would mix another screen's pixels into this item's watch sample.
            for bar in matchingBars {
                if let captured = Self.crop(candidate.frame, from: bar.image, barFrame: bar.frame, scale: scale) {
                    return captured
                }
            }
        }
        return nil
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
    /// - Returns: The area to crop, falling back to the item frame when no slot matches.
    private static func cropFrame(for item: MenuBarItemSnapshot, layout: HostedMenuBarReader.BarLayout) -> CGRect {
        var area = item.frame
        if item.bundleIdentifier != HostedMenuBarReader.menuBarAgentBundleID,
           let slot = layout.slots.first(where: {
               $0.minX <= item.frame.midX && item.frame.midX < $0.maxX
                   && abs($0.midY - item.frame.midY) <= DisplayGeometry.menuBarBandTolerance + 20
           }) {
            area = slot
        }
        for pill in layout.liveActivities where pill.maxX > area.minX && pill.minX < area.maxX {
            if pill.midX < area.midX {
                area = CGRect(x: pill.maxX, y: area.minY, width: area.maxX - pill.maxX, height: area.height)
            } else {
                area = CGRect(x: area.minX, y: area.minY, width: pill.minX - area.minX, height: area.height)
            }
        }
        return area
    }

    /// Captures every MenuBarAgent menu bar window (macOS 27+), one per display.
    /// Hidden items can remain painted in the bar window after the collapsed spacer conceals them on screen.
    /// - Parameters:
    ///   - shareable: Current shareable content.
    ///   - scale: Backing scale factor.
    /// - Returns: Each bar image and its frame in global CoreGraphics coordinates.
    private func captureHostedBars(from shareable: SCShareableContent, scale: CGFloat) async -> [(image: CGImage, frame: CGRect)] {
        let bars = shareable.windows.filter { window in
            window.owningApplication?.bundleIdentifier == HostedMenuBarReader.menuBarAgentBundleID
                && window.frame.width >= Self.hostedBarMinWidth
                && window.frame.height <= Self.hostedBarMaxHeight
        }
        var captured: [(image: CGImage, frame: CGRect)] = []
        for bar in bars {
            let config = SCStreamConfiguration()
            config.width = max(1, Int((bar.frame.width * scale).rounded()))
            config.height = max(1, Int((bar.frame.height * scale).rounded()))
            config.scalesToFit = false
            config.showsCursor = false
            config.backgroundColor = .clear
            guard let image = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: bar),
                configuration: config
            ) else {
                continue
            }
            // The next loop iteration's capture can recycle this image's ScreenCaptureKit
            // buffer before any crop reads it. Copy here, before the next `await`, or the
            // whole-bar image shares buffer memory that macOS frees on its own schedule.
            guard let owned = IconImageComparator.ownedBitmapCopy(image) else {
                continue
            }
            captured.append((owned, bar.frame))
        }
        return captured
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

    /// True when the crop is a real status glyph rather than a sliver of a neighbor or an empty folded slot.
    nonisolated public static func isUsableMenuBarGlyph(_ image: CGImage) -> Bool {
        guard hasVisiblePixels(image), let bounds = opaqueBounds(image) else { return false }
        let span = bounds.width / CGFloat(max(image.width, 1))
        let inset = bounds.minX >= 4 && bounds.maxX <= CGFloat(image.width) - 4
        return span >= 0.35 && inset && bounds.height >= 8
    }

    /// Bounding box of pixels that are noticeably opaque. Nil when the image is blank.
    nonisolated static func opaqueBounds(_ image: CGImage) -> CGRect? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0
        var any = false
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > visibleAlphaThreshold {
                any = true
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        guard any else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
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
              isUsableMenuBarGlyph(cropped) else {
            return nil
        }
        // The crop can share buffer memory with the whole-bar capture; keep an owned copy.
        // Never return the shared crop: a later draw of it crashes on macOS's recycled buffer.
        guard let owned = IconImageComparator.ownedBitmapCopy(cropped) else {
            return nil
        }
        let size = NSSize(width: itemFrame.width, height: barFrame.height)
        return CapturedMenuItemIcon(image: NSImage(cgImage: owned, size: size), isLiveMenuBarCapture: true, logicalSize: size)
    }
}
