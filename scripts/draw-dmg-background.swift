// Draws the background of the installer window.
// Usage: swift scripts/draw-dmg-background.swift <output.tiff>   (called by make-dmg-layout.sh)
import AppKit

/// Window content size in points. The icon centers match make-dmg-layout.sh, which counts from the top.
let size = NSSize(width: 640, height: 400)
let iconCenters = (app: NSPoint(x: 170, y: 182), applications: NSPoint(x: 470, y: 182))

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func drawCentered(_ text: String, font: NSFont, color: NSColor, baselineY: CGFloat) {
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    string.draw(at: NSPoint(x: (size.width - string.size().width) / 2, y: baselineY))
}

func draw() {
    NSGradient(starting: color(0xF3F7FD), ending: color(0xD3E0F3))!.draw(in: NSRect(origin: .zero, size: size), angle: -90)

    // A faint menu bar with the three dots, like the app icon.
    color(0x171C26).setFill()
    NSBezierPath(roundedRect: NSRect(x: 263, y: 344, width: 114, height: 22), xRadius: 11, yRadius: 11).fill()
    color(0x0A7BFF).setFill()
    NSBezierPath(roundedRect: NSRect(x: 271, y: 351, width: 26, height: 8), xRadius: 4, yRadius: 4).fill()
    NSColor.white.setFill()
    for x in [338, 349, 360] as [CGFloat] {
        NSBezierPath(ovalIn: NSRect(x: x, y: 352, width: 6, height: 6)).fill()
    }

    drawCentered("将 BarTidy 拖到「应用程序」文件夹", font: .systemFont(ofSize: 17, weight: .semibold), color: color(0x1B2433), baselineY: 306)
    drawCentered("Drag BarTidy into the Applications folder", font: .systemFont(ofSize: 12.5), color: color(0x5A6880), baselineY: 286)

    // Arrow between the two icons.
    let y = iconCenters.app.y, middle = (iconCenters.app.x + iconCenters.applications.x) / 2
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: middle - 36, y: y))
    arrow.line(to: NSPoint(x: middle + 34, y: y))
    arrow.move(to: NSPoint(x: middle + 16, y: y + 18))
    arrow.line(to: NSPoint(x: middle + 35, y: y))
    arrow.line(to: NSPoint(x: middle + 16, y: y - 18))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    color(0x0A7BFF).setStroke()
    arrow.stroke()
}

let image = NSImage(size: size)
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    image.addRepresentation(bitmap)
}
try image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
