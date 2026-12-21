import Foundation
import CoreGraphics
import ImageIO

/// How long a changed watched icon stays on the main menu bar.
public enum IconWatchShowMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Keep the icon revealed for a user-set number of seconds.
    case timed
    /// Keep the icon revealed until it matches the saved baseline again.
    case always

    public var id: String { rawValue }
}

/// Allowed timed-show range: tens of seconds through tens of minutes.
public enum IconWatchDuration {
    public static let minimumSeconds: Double = 10
    public static let maximumSeconds: Double = 60 * 60
    public static let defaultSeconds: Double = 30
    public static let stepSeconds: Double = 10

    public static func clamp(_ seconds: Double) -> Double {
        min(maximumSeconds, max(minimumSeconds, seconds))
    }
}

/// Hidden-item sampling policy for icon-change alerts.
public enum IconWatchProbePolicy {
    /// Seconds after launch during which a folded unknown sample waits instead of moving onto the main bar.
    public static let startupSettleSeconds: TimeInterval = 8

    /// A single post-launch mismatch waits for one confirming sample before revealing.
    public static func shouldRevealMismatch(previousMismatch: Bool, currentlyMatchesBaseline: Bool) -> Bool {
        !currentlyMatchesBaseline && previousMismatch
    }

    /// Watch comparisons wait until launch layout has settled, so a restart crop cannot
    /// flash Hidden items onto the main bar.
    public static func shouldEvaluate(
        launchedAt: Date,
        now: Date = Date(),
        settleSeconds: TimeInterval = startupSettleSeconds
    ) -> Bool {
        now.timeIntervalSince(launchedAt) >= settleSeconds
    }

}

/// Periodic reads must never move an item just to find out whether it changed.
public enum IconWatchHiddenSamplePolicy {
    public static func needsTemporaryReveal(
        isOffscreen: Bool,
        section: MenuBarSection,
        hasLiveGlyph: Bool,
        manualBaseline: Bool = false
    ) -> Bool {
        manualBaseline && !hasLiveGlyph && (isOffscreen || section != .shown)
    }
}

/// A missing Dock item is unknown, not an empty badge. Never persist badge text.
public struct DockBadgeWatch {
    private var initial: [String: String] = [:]
    public init() {}

    public mutating func reset(_ key: String) { initial.removeValue(forKey: key) }

    public mutating func matches(key: String, label: String?) -> Bool? {
        guard let label else { return nil }
        if initial[key] == nil || label.isEmpty { initial[key] = label }
        return initial[key] == label
    }
}

/// Pixel comparison for watched menu bar glyphs.
public enum IconImageComparator {
    /// Mean per-channel difference, 0...1, above which two captures count as different.
    public static let defaultThreshold: Double = 0.045

    /// True when the two images look the same within `threshold`.
    public static func matches(_ lhs: CGImage, _ rhs: CGImage, threshold: Double = defaultThreshold) -> Bool {
        difference(lhs, rhs) <= threshold
    }

    /// Renders `image` into a freshly allocated, self-owned bitmap.
    /// ScreenCaptureKit results can share buffer memory that macOS recycles on its own
    /// schedule; drawing such an image after an `await` has crashed the process with a
    /// freed data provider (`rip_image_data_key_is_equal`, SIGSEGV). Copying at capture
    /// time keeps every later draw on storage this process owns. The source color space
    /// is kept for RGB images, so a copy still compares identical to its source.
    public static func ownedBitmapCopy(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Mean absolute channel difference after aligning both glyphs.
    /// Crops ignore menu-bar height padding, so the same icon captured from a 30pt
    /// secondary bar and a 33pt built-in bar still matches. Transparent padding is
    /// ignored so a red dot, recolor, or reshaped glyph is not diluted below the
    /// threshold. A tiny fill drift on the same glyph still matches.
    public static func difference(_ lhs: CGImage, _ rhs: CGImage) -> Double {
        let width = 32
        let height = 32
        guard let left = rgbaBytes(normalizedGlyph(lhs), width: width, height: height),
              let right = rgbaBytes(normalizedGlyph(rhs), width: width, height: height),
              left.count == right.count,
              !left.isEmpty else {
            return 1
        }
        var total = 0
        var counted = 0
        var strongColorChanges = 0
        var silhouetteChanges = 0
        var neutralInversion = true
        var index = 0
        while index < left.count {
            let leftAlpha = left[index + 3]
            let rightAlpha = right[index + 3]
            if leftAlpha >= 16 || rightAlpha >= 16 {
                let a = left[index...index + 2]
                let b = right[index...index + 2]
                let chromaA = Int(a.max()!) - Int(a.min()!)
                let chromaB = Int(b.max()!) - Int(b.min()!)
                if max(chromaA, chromaB) > 60 && zip(a, b).contains(where: { abs(Int($0) - Int($1)) > 80 }) {
                    strongColorChanges += 1
                }
                if abs(Int(leftAlpha) - Int(rightAlpha)) > 160 { silhouetteChanges += 1 }
                if max(chromaA, chromaB) > 12 || abs(Int(leftAlpha) - Int(rightAlpha)) > 24
                    || abs(Int(left[index]) + Int(right[index]) - Int(leftAlpha)) > 48 {
                    neutralInversion = false
                }
                for channel in 0..<4 {
                    total += abs(Int(left[index + channel]) - Int(right[index + channel]))
                }
                counted += 4
            }
            index += 4
        }
        if counted == 0 {
            for offset in 0..<left.count {
                total += abs(Int(left[offset]) - Int(right[offset]))
            }
            counted = left.count
        }
        if neutralInversion && counted > 0 { return 0 }
        // An inset dot or hole can occupy very few pixels of a dense icon.
        let localChange = strongColorChanges >= 3 || silhouetteChanges >= 36
        return max(localChange ? 0.05 : 0, Double(total) / Double(counted * 255))
    }

    private static func rgbaBytes(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        // `data: nil` + `context.data` (not `&array`): an inout-to-pointer conversion is only
        // valid for the duration of the call, and a CGContext must outlive it.
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        return Array(UnsafeBufferPointer(start: pixels, count: width * height * 4))
    }

    /// Crops to the opaque glyph and letterboxes it so bar-height padding cannot shift the comparison.
    private static func normalizedGlyph(_ image: CGImage) -> CGImage {
        let foreground = removingUniformBackground(image)
        let cropped = cropToOpaqueGlyph(foreground) ?? foreground
        return letterbox(cropped, size: 32) ?? cropped
    }

    /// Only remove a solid, opaque border. Never key out a color in a transparent status item.
    private static func removingUniformBackground(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard w > 2, h > 2, let context = CGContext(data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.bindMemory(to: UInt32.self, capacity: w * h)
        let background = pixels[0]
        guard data.load(fromByteOffset: 3, as: UInt8.self) == 255 else { return image }
        for x in 0..<w where pixels[x] != background || pixels[(h - 1) * w + x] != background { return image }
        for y in 0..<h where pixels[y * w] != background || pixels[y * w + w - 1] != background { return image }
        var foregroundCount = 0
        for i in 0..<(w * h) {
            if pixels[i] == background { pixels[i] = 0 } else { foregroundCount += 1 }
        }
        return foregroundCount == 0 ? image : context.makeImage() ?? image
    }

    private static func cropToOpaqueGlyph(_ image: CGImage) -> CGImage? {
        guard let bounds = opaqueBounds(image) else { return nil }
        let padded = bounds.insetBy(dx: -1, dy: -1).intersection(
            CGRect(x: 0, y: 0, width: image.width, height: image.height)
        )
        guard padded.width >= 1, padded.height >= 1 else { return nil }
        return image.cropping(to: padded.integral)
    }

    private static func opaqueBounds(_ image: CGImage) -> CGRect? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let bytes = rgbaBytes(image, width: width, height: height) else {
            return nil
        }
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] >= 16 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private static func letterbox(_ image: CGImage, size: Int) -> CGImage? {
        // `data: nil` (not `&bytes`): an inout-to-pointer conversion is only valid for the
        // duration of the call, and this CGContext is used after init returns. A nil buffer
        // is allocated and zeroed by CoreGraphics itself.
        guard let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .medium
        context.clear(CGRect(x: 0, y: 0, width: size, height: size))
        let scale = min(CGFloat(size) / CGFloat(max(image.width, 1)), CGFloat(size) / CGFloat(max(image.height, 1)))
        let drawWidth = CGFloat(image.width) * scale
        let drawHeight = CGFloat(image.height) * scale
        let originX = (CGFloat(size) - drawWidth) / 2
        let originY = (CGFloat(size) - drawHeight) / 2
        context.draw(image, in: CGRect(x: originX, y: originY, width: drawWidth, height: drawHeight))
        return context.makeImage()
    }
}

/// One temporary reveal of a watched item on the main menu bar.
public struct IconWatchRevealSession: Equatable, Sendable {
    public let itemKey: String
    public let previousSection: MenuBarSection
    public let previousRule: MenuBarSection?
    public let startedAt: Date
    public let expiresAt: Date?

    public init(
        itemKey: String,
        previousSection: MenuBarSection,
        previousRule: MenuBarSection?,
        startedAt: Date,
        expiresAt: Date?
    ) {
        self.itemKey = itemKey
        self.previousSection = previousSection
        self.previousRule = previousRule
        self.startedAt = startedAt
        self.expiresAt = expiresAt
    }

    /// Timed reveals expire at `expiresAt`. Always-show reveals expire only after the icon matches again.
    public func shouldEnd(now: Date, currentlyMatchesBaseline: Bool?, mode: IconWatchShowMode) -> Bool {
        switch mode {
        case .timed:
            if currentlyMatchesBaseline == true { return true }
            guard let expiresAt else { return false }
            return now >= expiresAt
        case .always:
            return currentlyMatchesBaseline == true
        }
    }

    /// Restore the previous zone unless the owner changed this item's saved layout rule.
    public func shouldRestorePreviousZone(currentRule: MenuBarSection?) -> Bool {
        currentRule == previousRule
    }
}

/// Compares a live watch sample with the saved baseline.
/// A changed pid-specific title counts as a mismatch even when a crop still looks similar,
/// because a folded or partial crop can miss a badge. Pixels decide when titles cannot.
/// Two lookalike icons stay independent because the title is read by process ID.
public enum IconWatchObservation {
    /// True when the live sample matches, false when it changed, and nil when neither pixels nor titles can decide.
    public static func matchesBaseline(
        liveImage: CGImage?,
        baselineImage: CGImage?,
        liveSignal: String?,
        baselineSignal: String?
    ) -> Bool? {
        let live = liveSignal?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let baseline = baselineSignal?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !live.isEmpty, !baseline.isEmpty, live != baseline {
            return false
        }
        if let liveImage, let baselineImage {
            return IconImageComparator.matches(liveImage, baselineImage)
        }
        guard !live.isEmpty, !baseline.isEmpty else { return nil }
        return live == baseline
    }
}

/// Decides whether a still-changed watched icon may start another reveal.
public enum IconWatchRevealGate {
    /// Timed mode hides after the duration even if the icon still differs.
    /// That same mismatch stays hidden until the icon matches the baseline again.
    public static func shouldStartReveal(
        currentlyMatchesBaseline: Bool,
        suppressedUntilMatch: Bool,
        mode: IconWatchShowMode
    ) -> Bool {
        guard !currentlyMatchesBaseline else { return false }
        if mode == .timed && suppressedUntilMatch { return false }
        return true
    }

    /// After a timed reveal ends while the icon still differs, wait for a match before showing it again.
    public static func shouldSuppressUntilMatch(
        mode: IconWatchShowMode,
        currentlyMatchesBaseline: Bool
    ) -> Bool {
        mode == .timed && !currentlyMatchesBaseline
    }
}

/// On-disk baseline captures for watched icons.
public final class IconWatchBaselineStore {
    public let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.directory = base
                .appendingPathComponent("BarTidy", isDirectory: true)
                .appendingPathComponent("IconWatchBaselines", isDirectory: true)
        }
    }

    public func fileURL(for key: String) -> URL? {
        encodedURL(for: key, suffix: ".png")
    }

    /// Sidecar file for the hosted button title saved with the baseline image.
    public func signalURL(for key: String) -> URL? {
        encodedURL(for: key, suffix: ".sig")
    }

    private func encodedURL(for key: String, suffix: String) -> URL? {
        guard let name = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            return nil
        }
        return directory.appendingPathComponent(name + suffix, isDirectory: false)
    }

    public func loadImage(for key: String) -> CGImage? {
        guard let url = fileURL(for: key),
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        // Materialize a plain, self-owned bitmap right away. The ImageIO result decodes
        // lazily and keeps a decode-cache entry that dies independently of the image;
        // drawing such an image later has crashed the process in the RIP data cache
        // (rip_image_data_key_is_equal, SIGSEGV). An owned copy draws only from memory
        // this process owns. Same pixels: the copy renders 1:1.
        return IconImageComparator.ownedBitmapCopy(decoded)
    }

    /// Saved badge or label for a watched item. Nil when none has been recorded yet.
    public func loadSignal(for key: String) -> String? {
        guard let url = signalURL(for: key),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Records the hosted button title that belonged to the baseline appearance.
    @discardableResult
    public func saveSignal(_ signal: String, for key: String) -> Bool {
        let trimmed = signal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = signalURL(for: key) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try trimmed.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    public func savePNG(_ data: Data, for key: String) -> Bool {
        guard let url = fileURL(for: key) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Writes a captured glyph as PNG. Returns false when encoding or the disk write fails.
    @discardableResult
    public func saveImage(_ image: CGImage, for key: String) -> Bool {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            return false
        }
        return savePNG(data as Data, for: key)
    }
}
