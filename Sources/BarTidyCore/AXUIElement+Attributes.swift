import ApplicationServices

/// 读取辅助功能属性；不支持、缺失或超时都返回 nil。
extension AXUIElement {
    /// 单个应用的等待上限，避免一个卡死的应用拖住整次读取（系统默认 6 秒）。
    static let defaultTimeout: Float = 0.25

    static func application(_ pid: pid_t, timeout: Float = defaultTimeout) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, timeout)
        return element
    }

    /// 全局坐标，原点在主屏左上角。
    var frame: CGRect? {
        guard let positionValue = attribute(kAXPositionAttribute), let sizeValue = attribute(kAXSizeAttribute),
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    var children: [AXUIElement] { elements(kAXChildrenAttribute) }

    /// 创建该元素的进程。
    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success ? pid : nil
    }

    func elements(_ name: String) -> [AXUIElement] {
        (attribute(name) as? [AXUIElement]) ?? []
    }

    func element(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func string(_ name: String) -> String? {
        attribute(name) as? String
    }

    private func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }
}
