import Foundation
import Carbon.HIToolbox
import BarTidyCore

/// Takes one key combination from every app. Carbon's hot keys need no permission, unlike a key event monitor.
@MainActor
final class GlobalHotKey {
    private static let signature: OSType = 0x4254_484B // "BTHK"

    var onPress: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Replaces the current combination.
    /// - Parameter shortcut: The new one, or nil for none.
    /// - Returns: False when macOS uses the combination itself or refuses it; then none is active.
    func register(_ shortcut: GlobalShortcut?) -> Bool {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let shortcut else { return true }
        let modifiers = Self.carbonFlags(of: shortcut.modifiers)
        guard !Self.isUsedByMacOS(keyCode: shortcut.keyCode, modifiers: modifiers), installHandler() else { return false }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        return RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(modifiers), id, GetEventDispatcherTarget(), 0, &hotKey) == noErr
    }

    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon calls back on the main thread.
            MainActor.assumeIsolated { hotKey.onPress?() }
            return noErr
        }
        // The app keeps this object until it quits, so the unretained reference stays valid.
        return InstallEventHandler(GetEventDispatcherTarget(), callback, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }

    /// Registering a combination like ⌘Space works, but macOS keeps handling it, so nothing would happen in BarTidy.
    private static func isUsedByMacOS(keyCode: Int, modifiers: Int) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let hotKeys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return hotKeys.contains { hotKey in
            hotKey[kHISymbolicHotKeyEnabled] as? Bool == true
                && hotKey[kHISymbolicHotKeyCode] as? Int == keyCode
                && hotKey[kHISymbolicHotKeyModifiers] as? Int == modifiers
        }
    }

    private static func carbonFlags(of modifiers: GlobalShortcut.Modifiers) -> Int {
        let flags: [(GlobalShortcut.Modifiers, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return flags.filter { modifiers.contains($0.0) }.map(\.1).reduce(0, |)
    }
}
