import Foundation

/// 系统自带菜单栏图标的名称和 SF Symbol。
public enum SystemMenuItems {
    public typealias Meta = (key: L10nKey, symbol: String)

    /// 没有名称的系统图标用它，不能和控制中心自己的符号相同。
    static let genericSymbol = "menubar.rectangle"
    static let systemUIServerBundleID = "com.apple.systemuiserver"
    /// macOS 26 上控制中心自己的窗口标题，更早的系统是 `BentoBox`。
    static let macOS26ControlCenterTitle = "BentoBox-0"

    /// macOS 14–26：控制中心的图标，按窗口标题。
    private static let controlCenterMeta: [String: Meta] = [
        "Clock": (.sysClock, "clock"),
        "BentoBox": (.sysControlCenter, "switch.2"),
        macOS26ControlCenterTitle: (.sysControlCenter, "switch.2"),
        "WiFi": (.sysWiFi, "wifi"),
        "Battery": (.sysBattery, "battery.100"),
        "Sound": (.sysSound, "speaker.wave.2"),
        "Bluetooth": (.sysBluetooth, "antenna.radiowaves.left.and.right"),
        "FocusModes": (.sysFocusModes, "moon.fill"),
        "NowPlaying": (.sysNowPlaying, "play.circle"),
        "ScreenMirroring": (.sysScreenMirroring, "rectangle.on.rectangle"),
        "Display": (.sysDisplay, "sun.max"),
        "AirDrop": (.sysAirDrop, "airplayaudio"),
        "KeyboardBrightness": (.sysKeyboardBrightness, "light.max"),
        "UserSwitcher": (.sysUserSwitcher, "person.crop.circle"),
        "AccessibilityShortcuts": (.sysAccessibilityShortcuts, "accessibility"),
        "Hearing": (.sysHearing, "ear"),
        // 快捷指令的图标，由控制中心显示。
        "Shortcuts": (.sysShortcuts, "square.2.layers.3d")
    ]

    /// SystemUIServer 显示的图标，按窗口标题。
    private static let systemUIServerMeta: [String: Meta] = [
        "TimeMachineMenuExtra.TMMenuExtraHost": (.sysTimeMachine, "clock.arrow.circlepath"),
        // macOS 26
        "com.apple.menuextra.TimeMachine": (.sysTimeMachine, "clock.arrow.circlepath")
    ]

    /// macOS 27：MenuBarAgent 的系统图标，按 `AXIdentifier`。
    private static let hostedMeta: [String: Meta] = [
        "com.apple.menuextra.clock": (.sysClock, "clock"),
        "com.apple.menuextra.controlcenter": (.sysControlCenter, "switch.2"),
        "com.apple.menuextra.wifi": (.sysWiFi, "wifi"),
        "com.apple.menuextra.focusmode": (.sysFocusModes, "moon.fill")
    ]

    /// - Parameters:
    ///   - isControlCenter: 图标是否由控制中心（27 上是 MenuBarAgent）显示。
    ///   - title: 窗口标题或 `AXIdentifier`。
    /// - Returns: 不认识的系统图标和其他应用的图标为 nil。
    public static func meta(isControlCenter: Bool, bundleID: String?, title: String) -> Meta? {
        if isControlCenter {
            return controlCenterMeta[title] ?? hostedMeta[title]
        }
        return bundleID == systemUIServerBundleID ? systemUIServerMeta[title] : nil
    }
}
