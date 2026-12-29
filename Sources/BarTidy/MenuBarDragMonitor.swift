import AppKit

/// Watches for the user ⌘-dragging an icon in the menu bar. Other apps own those icons, so only a global monitor sees it.
@MainActor
final class MenuBarDragMonitor {
    /// Movement that tells a drag from a ⌘-click.
    private static let minimumDistance: CGFloat = 4

    var onBegan: (() -> Void)?
    var onEnded: (() -> Void)?

    private var monitor: Any?
    private var startPoint: CGPoint?
    private var isDragging = false

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        let location = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            startPoint = event.modifierFlags.contains(.command) && Self.isInMenuBar(location) ? location : nil
        case .leftMouseDragged:
            guard let startPoint, !isDragging, abs(location.x - startPoint.x) >= Self.minimumDistance else { return }
            isDragging = true
            onBegan?()
        case .leftMouseUp:
            startPoint = nil
            guard isDragging else { return }
            isDragging = false
            onEnded?()
        default:
            break
        }
    }

    private static func isInMenuBar(_ point: CGPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return false }
        return point.y >= screen.visibleFrame.maxY
    }
}
