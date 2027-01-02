import AppKit
import Combine

/// 当前用户能不能看到屏幕：锁屏、息屏或切换到其他用户时，所有窗口都会报告为被遮挡。
@MainActor
enum ScreenSession {
    /// 这个键没有公开常量，未锁屏时不存在。
    private static let lockedKey = "CGSSessionScreenIsLocked"
    private static let unlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    static var isInUse: Bool {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
        // 读不到会话信息时按正常使用处理。
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return session[lockedKey] as? Bool != true && session[kCGSessionOnConsoleKey] as? Bool != false
    }

    /// 等到屏幕可用，并且菜单栏已经稳定了 `settleDelay` 纳秒。靠系统通知唤醒，等待期间不占 CPU。
    static func waitUntilInUse(settleDelay: UInt64) async {
        let workspace = NSWorkspace.shared.notificationCenter
        let changes = Publishers.Merge3(
            DistributedNotificationCenter.default().publisher(for: unlockedNotification),
            workspace.publisher(for: NSWorkspace.screensDidWakeNotification),
            workspace.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
        )
        .map { _ in () }
        .prepend(())
        // 稳定期间到达的通知留到下一轮处理。
        .buffer(size: 1, prefetch: .keepFull, whenFull: .dropOldest)
        for await _ in changes.values {
            try? await Task.sleep(nanoseconds: settleDelay)
            if isInUse { return }
        }
    }
}
