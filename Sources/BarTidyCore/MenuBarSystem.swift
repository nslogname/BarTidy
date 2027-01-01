import Foundation

/// 菜单栏的两种工作方式。整个应用只在这里按系统版本选择一次。
///
/// 不能改看窗口编号：macOS 26 和 27 的编号都超出 `CGWindowID` 的范围。
public enum MenuBarSystem: Sendable {
    /// macOS 14–26：每个图标是一个独立窗口。
    case window
    /// macOS 27 起：所有图标画在 MenuBarAgent 的一个窗口里。
    case hosted

    public static let current = MenuBarSystem(majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)

    public init(majorVersion: Int) {
        self = majorVersion >= 27 ? .hosted : .window
    }
}
