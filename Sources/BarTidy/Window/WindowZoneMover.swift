import CoreGraphics
import BarTidyCore

/// macOS 14–26：把图标移进某个分区。先用光标 ⌘ 拖动，没到位再通过窗口编号移动。
@MainActor
final class WindowZoneMover {
    /// 一次计划中的移动，以及 ⌘ 拖动的结果。
    struct Move {
        let item: MenuBarItemSnapshot
        let section: MenuBarSection
        /// 放到这个图标左边；nil 表示放在分区间隔器旁边。
        var neighborID: CGWindowID?
        /// 图标被应用菜单盖住、没有拖动时为 nil。
        let dragOutcome: IconMoveOutcome?
    }

    private static let pollInterval: UInt64 = 20_000_000
    private static let pollCount = 25
    /// 连续几次检查都没有图标在动，才移动下一个。
    private static let stillCheckCount = 4

    private let zoneItems: ZoneItems
    private let mover = IconMover()

    init(zoneItems: ZoneItems) {
        self.zoneItems = zoneItems
    }

    /// ⌘ 拖动图标，并等菜单栏停稳。
    func drag(_ item: MenuBarItemSnapshot, to point: CGPoint, screenBounds: CGRect) async -> IconMoveOutcome {
        let mover = self.mover
        let outcome = await Task.detached(priority: .userInitiated) {
            mover.move(item: item, to: point, screenBounds: screenBounds)
        }.value
        await waitForIconsToStop()
        return outcome
    }

    /// ⌘ 拖动没有把图标带进分区时，通过窗口移动它。
    ///
    /// 要在分区收起时调用：展开的分区放不下时，应用菜单会盖住图标和落点，macOS 26 显示的顺序也与保存的不同，
    /// 只有收起后才看得出图标在哪个分区。
    func finish(_ move: Move) async -> IconMoveOutcome {
        if let outcome = move.dragOutcome, outcome == .skippedUserInteracting { return outcome }
        let id = move.item.windowID
        let geometry = zoneItems.geometry()
        guard let frame = CGSBridge.shared.screenRect(for: id), SectionClassifier.isGeometryConsistent(geometry) else {
            return move.dragOutcome ?? .skippedOffscreen
        }
        if SectionClassifier.classify(itemFrame: frame, geometry: geometry) == move.section {
            if let outcome = move.dragOutcome { return outcome }
            if move.neighborID == nil { return .moved(newFrame: frame) }
        }
        let isPlaced = await place(id, in: move.section, leftOf: move.neighborID)
        await waitForIconsToStop()
        let newFrame = CGSBridge.shared.screenRect(for: id) ?? frame
        return isPlaced ? .moved(newFrame: newFrame) : .failedDidNotMove(before: frame, after: newFrame)
    }

    func place(_ id: CGWindowID, _ side: StatusWindowMover.Side, of anchor: CGWindowID) async -> Bool {
        await Task.detached(priority: .userInitiated) { StatusWindowMover.place(id, side, of: anchor) }.value
    }

    func spacerWindow(of section: MenuBarSection, in windows: [StatusWindowMover.StatusWindow]) -> CGWindowID? {
        let geometry = zoneItems.geometry()
        let spacerFrame = section == .alwaysHidden ? geometry.alwaysHiddenSpacerFrame : geometry.hiddenSpacerFrame
        return StatusWindowMover.window(at: spacerFrame, in: windows)?.id
    }

    private func place(_ id: CGWindowID, in section: MenuBarSection, leftOf neighbor: CGWindowID?) async -> Bool {
        guard await MouseButtons.waitForRelease(),
              let anchor = neighbor ?? spacerWindow(of: section, in: StatusWindowMover.windows()) else { return false }
        return await place(id, neighbor == nil && section == .shown ? .right : .left, of: anchor)
    }

    /// macOS 15 上，⌘ 拖动之后其他图标会滑动约 0.3 秒；这时算出的落点可能落进旁边的分区。
    private func waitForIconsToStop() async {
        var last = StatusWindowMover.windows()
        var stillChecks = 0
        for _ in 0..<Self.pollCount where stillChecks < Self.stillCheckCount {
            try? await Task.sleep(nanoseconds: Self.pollInterval)
            let now = StatusWindowMover.windows()
            stillChecks = now == last ? stillChecks + 1 : 0
            last = now
        }
    }
}
