import AppKit
import SwiftUI
import BarTidyCore

/// Settings control that records a `GlobalShortcut`: click it, then press the keys. Esc cancels.
struct ShortcutRecorder: View {
    @ObservedObject var appState: AppState
    @State private var keyMonitor: Any?

    private static let escapeKeyCode: UInt16 = 53

    private var isRecording: Bool {
        keyMonitor != nil
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                Text(title)
                    .frame(minWidth: 96)
            }
            if appState.preferences.toggleShortcut != nil, !isRecording {
                Button {
                    appState.setToggleShortcut(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(appState.t(.shortcutClear))
                .accessibilityLabel(appState.t(.shortcutClear))
            }
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }
    }

    private var title: String {
        isRecording ? appState.t(.shortcutRecording) : appState.preferences.toggleShortcut?.displayName ?? appState.t(.shortcutNone)
    }

    private func startRecording() {
        // Otherwise pressing the current combination again would toggle the zone.
        appState.suspendToggleShortcut()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            record(event)
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags
        if event.keyCode == Self.escapeKeyCode, flags.isDisjoint(with: [.control, .option, .shift, .command]) {
            stopRecording()
            return
        }
        let pairs: [(NSEvent.ModifierFlags, GlobalShortcut.Modifiers)] = [
            (.control, .control), (.option, .option), (.shift, .shift), (.command, .command)
        ]
        let shortcut = GlobalShortcut(
            keyCode: Int(event.keyCode),
            modifiers: GlobalShortcut.Modifiers(pairs.filter { flags.contains($0.0) }.map(\.1)),
            character: event.characters(byApplyingModifiers: []) ?? ""
        )
        guard shortcut.isUsable else {
            NSSound.beep()
            return
        }
        removeMonitor()
        appState.setToggleShortcut(shortcut)
    }

    private func stopRecording() {
        guard isRecording else { return }
        removeMonitor()
        appState.resumeToggleShortcut()
    }

    private func removeMonitor() {
        keyMonitor.map(NSEvent.removeMonitor)
        keyMonitor = nil
    }
}
