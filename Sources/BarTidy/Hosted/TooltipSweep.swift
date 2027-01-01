import AppKit
import BarTidyCore

/// macOS 27：光标停在 « 上时，系统会替叠在下面的图标弹出提示框，而且不会自己关。这里提前取消，漏掉的再关掉。
/// 怎样认出这种提示框见 `StrayTooltipSweeper`。
@MainActor
final class TooltipSweep {
    /// 提示框在光标停下约 1 秒后弹出，光标在菜单栏附近移动时要检查得勤一些。
    private static let fastInterval: TimeInterval = 0.15
    /// 光标停在菜单栏附近不动时，只看它有没有再动，间隔要比提示框弹出得快。
    private static let restingInterval: TimeInterval = 0.5
    private static let idleInterval: TimeInterval = 2
    /// 光标停下或离开后仍勤查这么久：提示框弹出得晚，与光标在哪里无关。
    private static let followUp: TimeInterval = 4
    private static let stackMaxAge: TimeInterval = 1

    private unowned let context: any MenuBarContext
    private var task: Task<Void, Never>?
    /// 每个还在屏幕上的提示框上次是什么时候关的，避免重复点击正在淡出的。
    private var dismissals: [CGWindowID: Date] = [:]
    /// 叠在 « 下面的图标，以及光标上次碰到它们的时间。
    private var touch = OverflowTouchTracker()
    private var stackReadDate = Date.distantPast

    init(context: any MenuBarContext) {
        self.context = context
    }

    /// 重新开始检查，正在进行的空闲等待随之结束。
    func start() {
        task?.cancel()
        task = Task { [weak self] in
            var lastSweep = Date.distantPast
            var lastNearMove = Date.distantPast
            var lastCursor: CGPoint?
            while !Task.isCancelled {
                guard let self else { return }
                let isNear = self.context.isCursorNearMenuBar
                let cursor = CursorGuard.currentCursorLocation()
                if isNear, cursor != lastCursor {
                    lastNearMove = Date()
                }
                lastCursor = cursor
                let mayOpenTooltip = Date().timeIntervalSince(lastNearMove) < Self.followUp || self.touch.isPending(now: Date())
                let isFast = mayOpenTooltip || self.context.isHiddenExpanded || self.touch.isStackShown
                try? await Task.sleep(for: .seconds(isFast ? Self.fastInterval : isNear ? Self.restingInterval : Self.idleInterval))
                if isFast {
                    // 分区展开着而光标在别处时，碰不到 «，等它过来再读。
                    await self.cancelPending(readsStack: mayOpenTooltip || !self.context.isHiddenExpanded)
                }
                if mayOpenTooltip || Date().timeIntervalSince(lastSweep) >= Self.idleInterval {
                    lastSweep = Date()
                    self.dismissOpen()
                }
            }
        }
    }

    func stop() {
        task?.cancel()
    }

    /// 光标碰过 « 下面的图标后，在提示框弹出之前取消它。
    /// - Parameter readsStack: 是否重新读 « 下面有哪些图标，要用辅助功能，比较慢。
    private func cancelPending(readsStack: Bool) async {
        guard context.permissions.accessibilityGranted, let cursor = CursorGuard.currentCursorLocation() else {
            return
        }
        if readsStack, Date().timeIntervalSince(stackReadDate) >= Self.stackMaxAge {
            stackReadDate = Date()
            let stack = await Task.detached(priority: .userInitiated) { HostedMenuBarReader.readOverflowStack() }.value
            touch.update(stack: stack)
        }
        let now = Date()
        touch.track(cursor: cursor, isExpanded: context.isHiddenExpanded || context.isAlwaysHiddenExpanded, now: now)
        let pids = touch.takePIDsToCancel(now: now)
        guard !pids.isEmpty else { return }
        // 发送点击会关掉应用已经打开的菜单或弹窗，有窗口的应用跳过。
        for pid in pids.subtracting(StrayTooltipSweeper.windowOwners()) {
            StrayTooltipSweeper.dismiss(pid: pid)
        }
    }

    /// 关掉已经弹出的错误提示框。
    private func dismissOpen() {
        let tooltips = StrayTooltipSweeper.onscreenTooltips()
        let openWindows = Set(tooltips.map(\.windowNumber))
        dismissals = dismissals.filter { openWindows.contains($0.key) }
        guard !tooltips.isEmpty, context.permissions.accessibilityGranted else {
            return
        }
        let owners = context.statusItemOwners(among: Set(tooltips.map(\.pid)))
        let now = Date()
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let cursor = CursorGuard.currentCursorLocation()
        let windowOwners = StrayTooltipSweeper.windowOwners()
        func strays(in tooltips: [StrayTooltipSweeper.TooltipWindow], visible: [pid_t: [CGRect]]) -> [StrayTooltipSweeper.TooltipWindow] {
            StrayTooltipSweeper.strays(
                in: tooltips, statusItemOwners: owners, visibleItemFrames: visible,
                frontmostPID: frontmost, cursor: cursor, windowOwners: windowOwners
            )
        }
        // 先粗筛，有可疑的提示框时才用辅助功能读图标位置。
        let candidates = strays(in: tooltips, visible: [:])
            .filter { StrayTooltipSweeper.needsDismissal(lastDismissal: dismissals[$0.windowNumber], now: now) }
        guard !candidates.isEmpty else {
            return
        }
        let visible = Dictionary(grouping: AccessibilityItems.readVisible(of: Set(candidates.map(\.pid))), by: \.pid)
            .mapValues { $0.map(\.frame) }
        for stray in strays(in: candidates, visible: visible) {
            StrayTooltipSweeper.dismiss(pid: stray.pid)
            dismissals[stray.windowNumber] = now
            let name = NSRunningApplication(processIdentifier: stray.pid)?.localizedName ?? "\(stray.pid)"
            context.log(.info, "已关闭 \(name) 被系统错误弹出的菜单栏提示框")
        }
    }
}
