import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit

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
    private var cache: [String: CapturedMenuItemIcon] = [:]

    public init() {}

    public func cachedIcon(for item: MenuBarItemSnapshot) -> CapturedMenuItemIcon? {
        cache[item.identity.persistenceKey]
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
                let key = item.identity.persistenceKey
                result[key] = cache[key] ?? fallbackIcon(for: item)
            }
            return result
        }

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        var scWindowsByID: [CGWindowID: SCWindow] = [:]

        if let shareable = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) {
            scWindowsByID = Dictionary(
                shareable.windows.map { ($0.windowID, $0) },
                uniquingKeysWith: { first, _ in first }
            )
        }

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
                ) {
                    let size = NSSize(width: scWindow.frame.width, height: scWindow.frame.height)
                    let nsImage = NSImage(cgImage: cgImage, size: size)
                    let captured = CapturedMenuItemIcon(
                        image: nsImage,
                        isLiveMenuBarCapture: true,
                        logicalSize: size
                    )
                    cache[key] = captured
                    result[key] = captured
                    continue
                }
            }

            result[key] = cache[key] ?? fallbackIcon(for: item)
        }

        return result
    }
}
