import Foundation
import CoreGraphics

/// Safe dynamic loader for private macOS CoreGraphics Services (CGS) symbols.
/// Uses dlopen/dlsym so missing symbols on future macOS versions degrade gracefully instead of crashing at launch.
public final class CGSBridge: @unchecked Sendable {
    public static let shared = CGSBridge()

    public typealias CGSConnectionID = UInt32
    public typealias CGSWindowID = UInt32

    private typealias MainConnectionFn = @convention(c) () -> CGSConnectionID
    private typealias SetConnectionPropertyFn = @convention(c) (CGSConnectionID, CGSConnectionID, CFString, CFTypeRef) -> CGError
    private typealias GetScreenRectForWindowFn = @convention(c) (CGSConnectionID, CGSWindowID, UnsafeMutablePointer<CGRect>) -> CGError
    private typealias GetWindowCountFn = @convention(c) (CGSConnectionID, CGSConnectionID, UnsafeMutablePointer<Int32>) -> CGError
    private typealias GetMenuBarWindowsFn = @convention(c) (
        CGSConnectionID, CGSConnectionID, Int32, UnsafeMutablePointer<CGSWindowID>, UnsafeMutablePointer<Int32>
    ) -> CGError
    private typealias SetWindowTagsFn = @convention(c) (CGSConnectionID, CGSWindowID, UnsafePointer<Int64>, Int32) -> CGError
    private typealias ClearWindowTagsFn = @convention(c) (CGSConnectionID, CGSWindowID, UnsafePointer<Int64>, Int32) -> CGError
    private typealias EventIsAppUnresponsiveFn = @convention(c) (CGSConnectionID, UnsafePointer<ProcessSerialNumber>) -> Bool

    private let mainConnectionFn: MainConnectionFn?
    private let setConnectionPropertyFn: SetConnectionPropertyFn?
    private let getScreenRectForWindowFn: GetScreenRectForWindowFn?
    private let getWindowCountFn: GetWindowCountFn?
    private let getMenuBarWindowsFn: GetMenuBarWindowsFn?
    private let setWindowTagsFn: SetWindowTagsFn?
    private let clearWindowTagsFn: ClearWindowTagsFn?

    private var backgroundCursorUnlocked = false
    private let lock = NSLock()

    private init() {
        let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)
        func load<T>(_ name: String, as type: T.Type) -> T? {
            guard let handle, let sym = dlsym(handle, name) else { return nil }
            return unsafeBitCast(sym, to: T.self)
        }

        self.mainConnectionFn = load("CGSMainConnectionID", as: MainConnectionFn.self)
        self.setConnectionPropertyFn = load("CGSSetConnectionProperty", as: SetConnectionPropertyFn.self)
        self.getScreenRectForWindowFn = load("CGSGetScreenRectForWindow", as: GetScreenRectForWindowFn.self)
        self.getWindowCountFn = load("CGSGetWindowCount", as: GetWindowCountFn.self)
        self.getMenuBarWindowsFn = load("CGSGetProcessMenuBarWindowList", as: GetMenuBarWindowsFn.self)
        self.setWindowTagsFn = load("CGSSetWindowTags", as: SetWindowTagsFn.self)
        self.clearWindowTagsFn = load("CGSClearWindowTags", as: ClearWindowTagsFn.self)
    }

    public var isAvailable: Bool {
        mainConnectionFn != nil
    }

    /// Unlocks `CGDisplayHideCursor` / `CGDisplayShowCursor` for a background (LSUIElement) app.
    /// Mirrors the `SetsCursorInBackground` connection property technique.
    @discardableResult
    public func enableBackgroundCursorControl() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if backgroundCursorUnlocked { return true }
        guard let mainConn = mainConnectionFn?(),
              let setProp = setConnectionPropertyFn else {
            return false
        }
        let key = "SetsCursorInBackground" as CFString
        let err = setProp(mainConn, mainConn, key, kCFBooleanTrue)
        if err == .success {
            backgroundCursorUnlocked = true
            return true
        }
        return false
    }

    /// Fetches the precise on-screen rectangle for a window directly from WindowServer.
    public func screenRect(for windowID: CGWindowID) -> CGRect? {
        guard let mainConn = mainConnectionFn?(),
              let getRect = getScreenRectForWindowFn else {
            return nil
        }
        var rect = CGRect.zero
        let err = getRect(mainConn, windowID, &rect)
        guard err == .success, !rect.isNull, !rect.isInfinite else {
            return nil
        }
        return rect
    }

    /// 所有菜单栏图标窗口的位置，包括屏幕外的。比 `CGWindowListCopyWindowInfo` 快得多，用来判断菜单栏有没有变化。
    /// - Returns: 系统没有这个接口或调用失败时为 nil。
    public func menuBarWindowFrames() -> [CGWindowID: CGRect]? {
        guard let connection = mainConnectionFn?(), let getWindowCountFn, let getMenuBarWindowsFn else { return nil }
        var capacity: Int32 = 0
        guard getWindowCountFn(connection, 0, &capacity) == .success, capacity > 0 else { return nil }
        var windows = [CGSWindowID](repeating: 0, count: Int(capacity))
        var count: Int32 = 0
        guard getMenuBarWindowsFn(connection, 0, capacity, &windows, &count) == .success, count > 0 else { return nil }
        return Dictionary(windows.prefix(Int(count)).map { ($0, screenRect(for: $0) ?? .null) }, uniquingKeysWith: { first, _ in first })
    }

    /// Marks a floating panel window as sticky across Spaces (tag bit 0x2).
    @discardableResult
    public func setStickyWindowTag(windowNumber: Int, enabled: Bool) -> Bool {
        guard windowNumber > 0,
              let windowID = CGSWindowID(exactly: windowNumber),
              let mainConn = mainConnectionFn?() else {
            return false
        }
        var tags: Int64 = 0x2
        if enabled {
            guard let setTags = setWindowTagsFn else { return false }
            return setTags(mainConn, windowID, &tags, 64) == .success
        } else {
            guard let clearTags = clearWindowTagsFn else { return false }
            return clearTags(mainConn, windowID, &tags, 64) == .success
        }
    }
}
