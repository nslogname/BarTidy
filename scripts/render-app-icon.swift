// Renders Resources/AppIcon.svg with the usual soft shadow.
// Usage: swift scripts/render-app-icon.swift <icon.svg> <pixels>=<output.png>…   (called by make-app-icon.sh)
import AppKit

let arguments = CommandLine.arguments
guard arguments.count > 2, let icon = NSImage(contentsOfFile: arguments[1]) else {
    fatalError("usage: render-app-icon.swift <icon.svg> <pixels>=<output.png>…")
}

for output in arguments.dropFirst(2) {
    let parts = output.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2, let pixels = Int(parts[0]),
          let bitmap = NSBitmapImageRep(
              bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
          ) else {
        fatalError("cannot render \(output)")
    }
    let scale = CGFloat(pixels) / 1024
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
    shadow.shadowBlurRadius = 20 * scale

    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    shadow.set()
    icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.current = nil
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: parts[1]))
}
