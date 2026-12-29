import AppKit
import BarTidyCore

/// Draws the marks of gaps and zone dividers.
enum GapImage {
    private static let height: CGFloat = 16
    private static let lineWidth: CGFloat = 1
    private static let lineOpacity: CGFloat = 0.5
    private static let dotDiameter: CGFloat = 4
    private static let symbolSize: CGFloat = 11

    static func image(for gap: MenuBarGap) -> NSImage {
        // macOS 27 leaves out a status item without an image, so an empty gap gets a blank one.
        let image = NSImage(size: NSSize(width: gap.width, height: height), flipped: false) { rect in
            draw(gap, in: rect)
            return true
        }
        image.isTemplate = gap.color == .automatic
        return image
    }

    /// The line shown on a zone's spacer.
    static func divider(width: CGFloat) -> NSImage {
        image(for: MenuBarGap(width: width, mark: .line))
    }

    private static func draw(_ gap: MenuBarGap, in rect: NSRect) {
        let color = nsColor(gap.color)
        switch gap.mark {
        case .none:
            break
        case .line:
            color.withAlphaComponent(lineOpacity).setFill()
            NSRect(x: rect.midX - lineWidth / 2, y: rect.minY, width: lineWidth, height: rect.height).fill()
        case .dot:
            color.setFill()
            NSBezierPath(ovalIn: NSRect(
                x: rect.midX - dotDiameter / 2, y: rect.midY - dotDiameter / 2, width: dotDiameter, height: dotDiameter
            )).fill()
        case .symbol:
            let configuration = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            guard let symbol = NSImage(systemSymbolName: gap.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) else { return }
            symbol.draw(in: NSRect(
                x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                width: symbol.size.width, height: symbol.size.height
            ))
        }
    }

    private static func nsColor(_ color: MenuBarGap.MarkColor) -> NSColor {
        switch color {
        case .automatic: return .black
        case .gray: return .systemGray
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        }
    }
}
