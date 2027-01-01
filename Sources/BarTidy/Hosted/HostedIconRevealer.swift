import CoreGraphics
import BarTidyCore

/// macOS 27：改写位置来移出和放回图标。运行中的图标会马上移动，不用重启 MenuBarAgent。
@MainActor
final class HostedIconRevealer: IconRevealing {
    private struct Spot {
        let key: String
        /// 原来在图标右边的键，放回时放到它左边。
        let neighbor: String
        /// 移出后挨着的键。
        let anchor: String
        let isLeftOfAnchor: Bool
    }

    private nonisolated static let pollInterval: Duration = .milliseconds(20)
    /// 新位置通常在 0.05 秒内生效。
    private nonisolated static let pollCount = 40

    private let spacers: HostedSpacerLayout
    private let positions: AgentPositions

    private(set) var revealedItem: MenuBarItemSnapshot?
    private var spot: Spot?

    init(spacers: HostedSpacerLayout, positions: AgentPositions) {
        self.spacers = spacers
        self.positions = positions
    }

    func reveal(_ item: MenuBarItemSnapshot, besideToggle: Bool) async -> Bool {
        guard await MouseButtons.waitForRelease(), let spot = findSpot(for: item, besideToggle: besideToggle) else { return false }
        revealedItem = item
        self.spot = spot
        let isSaved = place(spot.key, leftOf: spot.isLeftOfAnchor, spot.anchor)
        let isRevealed = isSaved ? await hasAppeared(item) : false
        if !isRevealed {
            await putBack()
        }
        return isRevealed
    }

    @discardableResult
    func putBack() async -> Bool {
        guard spot != nil else { return true }
        guard await MouseButtons.waitForRelease(), let spot = takeSpot() else { return false }
        return place(spot.key, leftOf: true, spot.neighbor)
    }

    func putBackBeforeQuitting() {
        guard let spot = takeSpot() else { return }
        _ = place(spot.key, leftOf: true, spot.neighbor)
    }

    /// 位置按键保存，应用退出了也能放回，不会有剩下的图标。
    func returnStrays(_ items: [MenuBarItemSnapshot]) async -> [MenuBarItemSnapshot] { [] }

    func forgetIfMovedByUser() {
        guard let spot else { return }
        let order = AgentPositions.order(of: MenuBarAgentLayout.readPositions())
        if MenuBarAgentLayout.order(order, placing: spot.key, leftOf: spot.isLeftOfAnchor, spot.anchor) != order {
            _ = takeSpot()
        }
    }

    private func takeSpot() -> Spot? {
        defer { (revealedItem, spot) = (nil, nil) }
        return spot
    }

    private func findSpot(for item: MenuBarItemSnapshot, besideToggle: Bool) -> Spot? {
        let saved = MenuBarAgentLayout.readPositions()
        let order = AgentPositions.order(of: saved)
        guard let key = item.menuBarAgentKey, let index = order.firstIndex(of: key), index > 0,
              let anchor = besideToggle ? spacers.toggleKey : spacers.anchors?.hiddenSpacerKey,
              saved[anchor] != nil else {
            return nil
        }
        return Spot(key: key, neighbor: order[index - 1], anchor: anchor, isLeftOfAnchor: besideToggle)
    }

    private func place(_ key: String, leftOf isLeft: Bool, _ anchor: String) -> Bool {
        let saved = MenuBarAgentLayout.readPositions()
        return MenuBarAgentLayout.order(AgentPositions.order(of: saved), placing: key, leftOf: isLeft, anchor)
            .map { positions.write($0, positions: saved) != nil } ?? false
    }

    /// 等图标停在菜单栏里，这样才点得中。
    private func hasAppeared(_ item: MenuBarItemSnapshot) async -> Bool {
        await Task.detached(priority: .userInitiated) { () -> Bool in
            var previous: CGRect?
            for _ in 0..<Self.pollCount {
                try? await Task.sleep(for: Self.pollInterval)
                let frame = HostedMenuBarScanner.liveFrame(of: item)
                if let frame, frame == previous { return true }
                previous = frame
            }
            return false
        }.value
    }
}
