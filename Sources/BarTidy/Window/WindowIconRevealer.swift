import CoreGraphics
import BarTidyCore

/// macOS 14–26：按窗口编号移出和放回图标。
@MainActor
final class WindowIconRevealer: IconRevealing {
    private struct Spot {
        let id: CGWindowID
        /// 原来在图标右边的窗口，放回时放到它左边。
        let neighbor: CGWindowID
        /// 移出后挨着的窗口。
        let anchor: CGWindowID
        let side: StatusWindowMover.Side
    }

    private struct Stray {
        let section: MenuBarSection
        var attemptsLeft = 3
    }

    private let zoneItems: ZoneItems
    private let mover: WindowZoneMover

    private(set) var revealedItem: MenuBarItemSnapshot?
    private var spot: Spot?
    /// 没能放回的图标，按持久键查。多半是应用中途退出：系统记住了最后的位置，下次启动时图标会出现在显示区。
    private var strays: [String: Stray] = [:]

    init(zoneItems: ZoneItems, mover: WindowZoneMover) {
        self.zoneItems = zoneItems
        self.mover = mover
    }

    func reveal(_ item: MenuBarItemSnapshot, besideToggle: Bool) async -> Bool {
        guard await MouseButtons.waitForRelease(), let spot = findSpot(for: item, besideToggle: besideToggle) else { return false }
        revealedItem = item
        self.spot = spot
        let isRevealed = await mover.place(spot.id, spot.side, of: spot.anchor)
        if !isRevealed {
            await putBack()
        }
        return isRevealed
    }

    @discardableResult
    func putBack() async -> Bool {
        guard spot != nil else { return true }
        guard await MouseButtons.waitForRelease(), let (item, spot) = takeSpot() else { return false }
        guard StatusWindowMover.windows().contains(where: { $0.id == spot.id }) else {
            strays[item.identity.persistenceKey] = Stray(section: item.currentSection)
            return true
        }
        if let neighbor = returnNeighbor(of: spot, section: item.currentSection), await mover.place(spot.id, .left, of: neighbor) {
            return true
        }
        strays[item.identity.persistenceKey] = Stray(section: item.currentSection)
        return false
    }

    func putBackBeforeQuitting() {
        guard let (item, spot) = takeSpot(), let neighbor = returnNeighbor(of: spot, section: item.currentSection) else { return }
        _ = StatusWindowMover.place(spot.id, .left, of: neighbor)
    }

    func returnStrays(_ items: [MenuBarItemSnapshot]) async -> [MenuBarItemSnapshot] {
        var returned: [MenuBarItemSnapshot] = []
        for item in items {
            let key = item.identity.persistenceKey
            guard let stray = strays.removeValue(forKey: key), item.currentSection == .shown else { continue }
            if let spacer = mover.spacerWindow(of: stray.section, in: StatusWindowMover.windows()),
               await MouseButtons.waitForRelease(), await mover.place(item.windowID, .left, of: spacer) {
                returned.append(item)
            } else if stray.attemptsLeft > 1 {
                strays[key] = Stray(section: stray.section, attemptsLeft: stray.attemptsLeft - 1)
            }
        }
        return returned
    }

    func forgetIfMovedByUser() {
        guard let spot else { return }
        let windows = StatusWindowMover.windows()
        let isInPlace = windows.first { $0.id == spot.id }
            .flatMap { StatusWindowMover.neighbor(of: $0, on: spot.side == .left ? .right : .left, in: windows) }?.id == spot.anchor
        if !isInPlace {
            _ = takeSpot()
        }
    }

    private func takeSpot() -> (MenuBarItemSnapshot, Spot)? {
        defer { (revealedItem, spot) = (nil, nil) }
        guard let revealedItem, let spot else { return nil }
        return (revealedItem, spot)
    }

    private func findSpot(for item: MenuBarItemSnapshot, besideToggle: Bool) -> Spot? {
        let windows = StatusWindowMover.windows()
        let geometry = zoneItems.geometry()
        let anchorFrame = besideToggle ? geometry.toggleFrame : geometry.hiddenSpacerFrame
        guard let window = windows.first(where: { $0.id == item.windowID }),
              let neighbor = StatusWindowMover.neighbor(of: window, on: .right, in: windows),
              let anchor = StatusWindowMover.window(at: anchorFrame, in: windows) else {
            return nil
        }
        return Spot(id: window.id, neighbor: neighbor.id, anchor: anchor.id, side: besideToggle ? .left : .right)
    }

    /// 放回时挨着的窗口：原来的邻居，它的应用已退出时用分区间隔器。
    private func returnNeighbor(of spot: Spot, section: MenuBarSection) -> CGWindowID? {
        let windows = StatusWindowMover.windows()
        if windows.contains(where: { $0.id == spot.neighbor }) {
            return spot.neighbor
        }
        return mover.spacerWindow(of: section, in: windows)
    }
}
