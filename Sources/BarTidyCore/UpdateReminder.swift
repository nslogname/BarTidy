import Foundation

/// 新版本提示的规则：多久查一次，哪些版本还要提示。
public enum UpdateReminder {
    public static let checkInterval: TimeInterval = 24 * 60 * 60
    /// 没网或 GitHub 限流时，过一会儿再试。
    public static let retryInterval: TimeInterval = 60 * 60

    public static func nextCheck(after now: Date, succeeded: Bool) -> Date {
        now.addingTimeInterval(succeeded ? checkInterval : retryInterval)
    }

    /// ••• 上要不要显示圆点。跳过的只是这一个版本，更新的版本照常提示。
    public static func showsBadge(for version: SemVer, preferences: BarTidyPreferences) -> Bool {
        preferences.skippedUpdateVersion != version.description
    }

    /// 要不要弹出卡片，每个版本只弹一次。
    public static func showsCard(for version: SemVer, preferences: BarTidyPreferences) -> Bool {
        showsBadge(for: version, preferences: preferences) && preferences.announcedUpdateVersion != version.description
    }
}
