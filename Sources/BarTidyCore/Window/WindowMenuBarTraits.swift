import Foundation

/// macOS 14–26 之间的差异。macOS 26 的特例都列在这里，其他代码按特性判断，不看版本号。
public struct WindowMenuBarTraits: Equatable, Sendable {
    /// 图标窗口都归控制中心所有，要靠辅助功能找出真正的应用。
    public let controlCenterOwnsWindows: Bool
    /// 能截取屏幕外的图标。macOS 26 会拒绝，而且尝试截取可能吞掉菜单栏的下一次点击。
    public let capturesHiddenIcons: Bool
    /// 松手前菜单栏多半已经给图标让出位置，但不是每次都让。
    public let makesRoomBeforeRelease: Bool

    public static let current = WindowMenuBarTraits(majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)

    /// - Parameter majorVersion: 用旧 SDK 构建的程序在 macOS 26 上可能读到 16。
    public init(majorVersion: Int) {
        let isTahoe = majorVersion >= 16
        controlCenterOwnsWindows = isTahoe
        capturesHiddenIcons = !isTahoe
        makesRoomBeforeRelease = isTahoe
    }
}
