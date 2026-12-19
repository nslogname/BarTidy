import AppKit

MainActor.assumeIsolated {
    if let existing = SingleInstance.otherInstance() {
        SingleInstance.handOff(to: existing)
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
