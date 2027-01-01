import AppKit
import BarTidyCore

/// 在 Popup Bar 里点击图标时，只把这一个图标移进菜单栏，之后再放回去，所在分区保持收起。
@MainActor
protocol IconRevealing: AnyObject {
    /// 此刻移出来的图标。
    var revealedItem: MenuBarItemSnapshot? { get }

    /// - Parameter besideToggle: 放到 ••• 左边，而不是显示区最左端。这样会挪动别的图标，但菜单栏满时最左端画不出来。
    /// - Returns: 失败时返回 false，图标已放回原分区。
    func reveal(_ item: MenuBarItemSnapshot, besideToggle: Bool) async -> Bool
    /// 放回原处；没有移出的图标时什么都不做。
    /// - Returns: 图标没能移动时返回 false。
    @discardableResult
    func putBack() async -> Bool
    /// 与 `putBack()` 相同，但会阻塞，供退出时使用。
    func putBackBeforeQuitting()
    /// 再次尝试放回之前没能放回的图标。
    /// - Returns: 这次移动了的图标。
    func returnStrays(_ items: [MenuBarItemSnapshot]) async -> [MenuBarItemSnapshot]
    /// 用户 ⌘ 拖动之后调用：如果拖的正是移出来的图标，就留在用户放的位置。
    func forgetIfMovedByUser()
}

enum MouseButtons {
    private static let pollInterval: Duration = .milliseconds(20)
    private static let pollCount = 100

    /// ••• 在按下时就响应。松开之前发送鼠标事件，它就收不到松开，会一直等待并卡住整个应用。
    /// - Returns: 一直没有松开时返回 false。
    @MainActor
    static func waitForRelease() async -> Bool {
        for _ in 0..<pollCount {
            try? await Task.sleep(for: pollInterval)
            if NSEvent.pressedMouseButtons == 0 { return true }
        }
        return false
    }
}
