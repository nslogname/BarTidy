import AppKit
import BarTidyCore

/// Brings a single hidden icon into the menu bar for a click in the Popup Bar, and puts it back, while its zone stays closed.
@MainActor
final class IconRevealer {
    /// Where the revealed icon was and is. Up to macOS 26 icons are told apart by window, on macOS 27 by MenuBarAgent key.
    private enum Spot {
        case window(StatusWindowSpot)
        case position(PositionSpot)
    }

    private struct StatusWindowSpot {
        let id: CGWindowID
        /// What was on the icon's right; it goes back to the left of that.
        let neighbor: CGWindowID
        /// What the icon stands beside now.
        let anchor: CGWindowID
        let side: StatusWindowMover.Side
    }

    private struct PositionSpot {
        let key: String
        let neighbor: String
        let anchor: String
        let side: StatusWindowMover.Side
    }

    private nonisolated static let pollInterval: Duration = .milliseconds(20)
    private static let mouseReleasePollCount = 100
    /// A new position normally takes effect within 0.05 s.
    private nonisolated static let hostedPollCount = 40

    private let statusBar: StatusBarController
    private let hostedSpacers: HostedSpacerLayout?
    /// Saves a right-to-left order of MenuBarAgent keys; false when that failed.
    private let saveOrder: (_ order: [String], _ positions: [String: Int]) -> Bool

    /// The icon that is out of its zone now.
    private(set) var revealedItem: MenuBarItemSnapshot?
    private var spot: Spot?
    /// Up to macOS 26: icons that could not be put back, by persistence key. Mostly their app quit meanwhile: macOS remembers
    /// the last place, so they come back in Shown at the next launch.
    private var strays: [String: Stray] = [:]

    private struct Stray {
        let section: MenuBarSection
        var attemptsLeft = 3
    }

    init(statusBar: StatusBarController, hostedSpacers: HostedSpacerLayout?, saveOrder: @escaping (_ order: [String], _ positions: [String: Int]) -> Bool) {
        self.statusBar = statusBar
        self.hostedSpacers = hostedSpacers
        self.saveOrder = saveOrder
    }

    /// - Parameter besideToggle: Puts the icon left of the toggle instead of at the left end of Shown. That moves other
    ///   icons, but in a full bar macOS would not draw it at the end.
    /// - Returns: False when it did not work; the icon is back in its zone then.
    func reveal(_ item: MenuBarItemSnapshot, besideToggle: Bool) async -> Bool {
        guard await waitForMouseRelease() else { return false }
        let found = (hostedSpacers != nil)
            ? positionSpot(for: item, besideToggle: besideToggle).map(Spot.position)
            : windowSpot(for: item, besideToggle: besideToggle).map(Spot.window)
        guard let found else { return false }
        revealedItem = item
        spot = found
        let isRevealed: Bool
        switch found {
        case .window(let spot):
            isRevealed = await place(spot.id, spot.side, of: spot.anchor)
        case .position(let spot):
            let isSaved = place(spot.key, spot.side, of: spot.anchor)
            isRevealed = isSaved ? await hasAppeared(item) : false
        }
        if !isRevealed {
            await putBack()
        }
        return isRevealed
    }

    /// Puts the icon back where it was. Does nothing when no icon is out of its zone.
    /// - Returns: False when the icon could not be moved. Up to macOS 26, `returnStrays(_:)` tries again later, also when its
    ///   app has quit.
    @discardableResult
    func putBack() async -> Bool {
        guard spot != nil else { return true }
        guard await waitForMouseRelease(), let (item, spot) = takeSpot() else { return false }
        switch spot {
        case .window(let spot):
            let windows = StatusWindowMover.windows()
            guard windows.contains(where: { $0.id == spot.id }) else {
                strays[item.identity.persistenceKey] = Stray(section: item.currentSection)
                return true
            }
            if let neighbor = returnNeighbor(of: spot, section: item.currentSection), await place(spot.id, .left, of: neighbor) {
                return true
            }
            strays[item.identity.persistenceKey] = Stray(section: item.currentSection)
            return false
        case .position(let spot):
            return place(spot.key, .left, of: spot.neighbor)
        }
    }

    /// Puts icons back that `putBack()` could not move, mostly because their app had quit; it may be running again by now.
    /// - Returns: The icons that were moved.
    func returnStrays(_ items: [MenuBarItemSnapshot]) async -> [MenuBarItemSnapshot] {
        var returned: [MenuBarItemSnapshot] = []
        for item in items {
            let key = item.identity.persistenceKey
            guard let stray = strays.removeValue(forKey: key), item.currentSection == .shown else { continue }
            if let spacer = spacerWindow(of: stray.section, in: StatusWindowMover.windows()),
               await waitForMouseRelease(), await place(item.windowID, .left, of: spacer) {
                returned.append(item)
            } else if stray.attemptsLeft > 1 {
                strays[key] = Stray(section: stray.section, attemptsLeft: stray.attemptsLeft - 1)
            }
        }
        return returned
    }

    /// Up to macOS 26: moves an icon into a zone for good, beside the zone's spacer or left of a given icon.
    /// - Returns: Whether the icon is there now.
    func place(_ id: CGWindowID, in section: MenuBarSection, leftOf neighbor: CGWindowID?) async -> Bool {
        guard await waitForMouseRelease(),
              let anchor = neighbor ?? spacerWindow(of: section, in: StatusWindowMover.windows()) else { return false }
        return await place(id, neighbor == nil && section == .shown ? .right : .left, of: anchor)
    }

    /// Same as `putBack()`, but blocks, for when BarTidy quits.
    func putBackBeforeQuitting() {
        guard let (item, spot) = takeSpot() else { return }
        switch spot {
        case .window(let spot):
            guard let neighbor = returnNeighbor(of: spot, section: item.currentSection) else { return }
            _ = StatusWindowMover.place(spot.id, .left, of: neighbor)
        case .position(let spot):
            _ = place(spot.key, .left, of: spot.neighbor)
        }
    }

    /// Call after the user ⌘-dragged an icon: when it was the revealed one, it stays where the user put it.
    func forgetIfMovedByUser() {
        let isInPlace: Bool
        switch spot {
        case .window(let spot):
            let windows = StatusWindowMover.windows()
            isInPlace = windows.first { $0.id == spot.id }
                .flatMap { StatusWindowMover.neighbor(of: $0, on: spot.side == .left ? .right : .left, in: windows) }?.id == spot.anchor
        case .position(let spot):
            let positions = MenuBarAgentLayout.readPositions()
            let order = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
            isInPlace = MenuBarAgentLayout.order(order, placing: spot.key, leftOf: spot.side == .left, spot.anchor) == order
        case nil:
            return
        }
        if !isInPlace {
            _ = takeSpot()
        }
    }

    private func takeSpot() -> (MenuBarItemSnapshot, Spot)? {
        defer { (revealedItem, spot) = (nil, nil) }
        guard let revealedItem, let spot else { return nil }
        return (revealedItem, spot)
    }

    /// The toggle acts on the press. Posting mouse events before the release would take that release away from the toggle,
    /// which then waits for it and blocks the whole app.
    private func waitForMouseRelease() async -> Bool {
        for _ in 0..<Self.mouseReleasePollCount {
            try? await Task.sleep(for: Self.pollInterval)
            if NSEvent.pressedMouseButtons == 0 { return true }
        }
        return false
    }

    // MARK: - Up to macOS 26

    private func windowSpot(for item: MenuBarItemSnapshot, besideToggle: Bool) -> StatusWindowSpot? {
        let windows = StatusWindowMover.windows()
        let geometry = statusBar.currentGeometry()
        let anchorFrame = besideToggle ? geometry.toggleFrame : geometry.hiddenSpacerFrame
        guard let window = windows.first(where: { $0.id == item.windowID }),
              let neighbor = StatusWindowMover.neighbor(of: window, on: .right, in: windows),
              let anchor = StatusWindowMover.window(at: anchorFrame, in: windows) else {
            return nil
        }
        return StatusWindowSpot(id: window.id, neighbor: neighbor.id, anchor: anchor.id, side: besideToggle ? .left : .right)
    }

    /// The window the icon goes to the left of: its old neighbor, or the zone's spacer when that app has quit.
    private func returnNeighbor(of spot: StatusWindowSpot, section: MenuBarSection) -> CGWindowID? {
        let windows = StatusWindowMover.windows()
        if windows.contains(where: { $0.id == spot.neighbor }) {
            return spot.neighbor
        }
        return spacerWindow(of: section, in: windows)
    }

    private func spacerWindow(of section: MenuBarSection, in windows: [StatusWindowMover.StatusWindow]) -> CGWindowID? {
        let geometry = statusBar.currentGeometry()
        let spacerFrame = section == .alwaysHidden ? geometry.alwaysHiddenSpacerFrame : geometry.hiddenSpacerFrame
        return StatusWindowMover.window(at: spacerFrame, in: windows)?.id
    }

    private func place(_ id: CGWindowID, _ side: StatusWindowMover.Side, of anchor: CGWindowID) async -> Bool {
        await Task.detached(priority: .userInitiated) { StatusWindowMover.place(id, side, of: anchor) }.value
    }

    // MARK: - macOS 27+

    private func positionSpot(for item: MenuBarItemSnapshot, besideToggle: Bool) -> PositionSpot? {
        let positions = MenuBarAgentLayout.readPositions()
        let order = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
        guard let key = item.menuBarAgentKey, let index = order.firstIndex(of: key), index > 0,
              let anchor = besideToggle ? hostedSpacers?.toggleKey : hostedSpacers?.anchors?.hiddenSpacerKey,
              positions[anchor] != nil else {
            return nil
        }
        return PositionSpot(key: key, neighbor: order[index - 1], anchor: anchor, side: besideToggle ? .left : .right)
    }

    private func place(_ key: String, _ side: StatusWindowMover.Side, of anchor: String) -> Bool {
        let positions = MenuBarAgentLayout.readPositions()
        let order = MenuBarAgentLayout.currentOrder(of: Set(positions.keys), positions: positions)
        return MenuBarAgentLayout.order(order, placing: key, leftOf: side == .left, anchor).map { saveOrder($0, positions) } ?? false
    }

    /// Waits until the icon rests in the bar, so a click meets it.
    private func hasAppeared(_ item: MenuBarItemSnapshot) async -> Bool {
        await Task.detached(priority: .userInitiated) { () -> Bool in
            var previous: CGRect?
            for _ in 0..<Self.hostedPollCount {
                try? await Task.sleep(for: Self.pollInterval)
                let frame = HostedMenuBarScanner.liveFrame(of: item)
                if let frame, frame == previous { return true }
                previous = frame
            }
            return false
        }.value
    }
}
